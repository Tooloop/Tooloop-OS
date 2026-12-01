#!/bin/bash

# get the path to the script
SCRIPT_PATH="`dirname \"$0\"`"                  # relative
SCRIPT_PATH="`( cd \"$SCRIPT_PATH\" && pwd )`"  # absolutized and normalized
if [ -z "$SCRIPT_PATH" ] ; then
  # error; for some reason, the path is not accessible
  # to the script (e.g. permissions re-evaled after suid)
  exit 1  # fail
fi

# exit if we’re not root
if [ $EUID != 0 ]; then
  echo "This script must be run as root."
  exit $exit_code
    exit 1
fi

# Set restart mode to list only so the installations can run unattended
sed -i "s/#\$nrconf{restart} = 'i';/\$nrconf{restart} = 'l';/" /etc/needrestart/needrestart.conf


# ------------------------------------------------------------------------------
# Update
# ------------------------------------------------------------------------------
echo " "
echo " "
echo "┏━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┓"
echo "┃                                       ┃"
echo "┃  1/3 --- Updating system              ┃"
echo "┃                                       ┃"
echo "┗━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┛"
echo " "
echo " "

# Updating system first
apt update -y
apt full-upgrade -y


# ------------------------------------------------------------------------------
# Packages
# ------------------------------------------------------------------------------
echo " "
echo " "
echo "┏━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┓"
echo "┃                                       ┃"
echo "┃  2/3 --- Installing base packages     ┃"
echo "┃                                       ┃"
echo "┗━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┛"
echo " "
echo " "

# Install base packages
apt install -y $(grep -vE "^\s*#" packages.list  | tr "\n" " ")

# ------------------------------------------------------------------------------
# Config
# ------------------------------------------------------------------------------
echo " "
echo " "
echo "┏━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┓"
echo "┃                                       ┃"
echo "┃  3/3 --- Configuring system           ┃"
echo "┃                                       ┃"
echo "┗━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┛"
echo " "
echo " "

# Allow shutdown commands without password and add tooloop scripts path to sudo
cat >/etc/sudoers.d/tooloop <<EOF
# find and autocomplete tooloop scripts using sudo
Defaults  secure_path="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin:/opt/tooloop/scripts"
# make an alias for wayvnc start and stop commands
Cmnd_Alias VNC_CMNDS = /bin/systemctl start wayvnc, /bin/systemctl stop wayvnc
# keep the wayland session environment across sudo (gui tools run via sudo)
Defaults env_keep += "XDG_RUNTIME_DIR WAYLAND_DISPLAY"
# allow these commands without using a password
tooloop     ALL=(ALL) NOPASSWD: /sbin/poweroff, /sbin/reboot, /sbin/shutdown, VNC_CMNDS
EOF

# Auto login
mkdir -p /etc/systemd/system/getty\@tty1.service.d
cat >/etc/systemd/system/getty\@tty1.service.d/autologin.conf <<EOF
[Service]
ExecStart=
ExecStart=/sbin/agetty --skip-login --noissue --autologin "tooloop" %I
EOF

# Create the /assets folder sctructure
mkdir -p /assets/data
mkdir -p /assets/logs
mkdir -p /assets/packages
mkdir -p /assets/presentation
mkdir -p /assets/screenshots

# Mount /assets folder to /media/assets so snaps have access to it
# https://askubuntu.com/questions/1228899/how-to-access-files-outside-of-home-in-snap-apps
mkdir /media/assets
if ! grep -q "/assets /media/assets" /etc/fstab; then
  echo "/assets /media/assets none bind,rw 0 0" | tee -a /etc/fstab
fi

# Silent boot
augtool<<EOF
set /files/etc/default/grub/GRUB_DEFAULT 0
set /files/etc/default/grub/GRUB_TIMEOUT 0
set /files/etc/default/grub/GRUB_CMDLINE_LINUX_DEFAULT \""console=tty12 quiet loglevel=3 rd.systemd.show_status=false rd.udev.log-priority=3\""
save
EOF

update-grub2

# Nice SSH banner
augtool<<EOF
set /files/etc/ssh/sshd_config/Banner /etc/issue.net
save
EOF

cat >/etc/issue.net <<EOF


     |                         |
   --|--     _____     _____   |       _____     _____     _____
     |      /     \   /     \  |      /     \   /     \   /     \\
     |     |       | |       | |     |       | |       | |       |
     |     |       | |       | |     |       | |       | |       |
      \___  \____ /   \____ /   \___  \____ /   \____ /  |  ____/
                                                         |
                              based on Ubuntu 26.04 LTS  |


Hint: There's a bunch of convenient aliases starting with tooloop-...
E.g. tooloop-presentation-stop, tooloop-settings

-------------------------------------------------------------------------

EOF

# Get rid of the last login message
touch /home/tooloop/.hushlogin
chown tooloop:tooloop /home/tooloop/.hushlogin

# Hide verbose kernel messages
cat >/etc/sysctl.d/20-quiet-printk.conf <<EOF
kernel.printk = 3 3 3 3
EOF

# Disable wait-online service to prevent the system from waiting forever on a 
# network connection. This will disable the following services:
# open-iscsi.service cloud-final.service cloud-config.service iscsid.service
# https://askubuntu.com/questions/972215/a-start-job-is-running-for-wait-for-network-to-be-configured-ubuntu-server-17-1
systemctl disable systemd-networkd-wait-online.service
systemctl mask systemd-networkd-wait-online.service

# Disable unattended upgrades
systemctl stop unattended-upgrades.service
systemctl disable unattended-upgrades.service
systemctl mask unattended-upgrades.service

# Copy bash config
cp "$SCRIPT_PATH"/files/bashrc /home/tooloop/.bashrc
chown tooloop:tooloop /home/tooloop/.bashrc

# Wayland session environment for every login shell (SSH + local console):
# both tooloop and root get XDG_RUNTIME_DIR/WAYLAND_DISPLAY pointing at the
# tooloop session, so GUI tools work from anywhere. See the file's header.
cp "$SCRIPT_PATH"/files/profile.d/tooloop-wayland.sh /etc/profile.d/
chmod 0644 /etc/profile.d/tooloop-wayland.sh

# Copy labwc theme
cp -R "$SCRIPT_PATH"/files/labwc-theme/* /usr/share/themes/

# Copy labwc config
mkdir -p /home/tooloop/.config
mkdir -p /home/tooloop/.config/labwc
cp -R "$SCRIPT_PATH"/files/labwc/* /home/tooloop/.config/labwc/

# Keyboard layout for the wayland session. labwc ignores /etc/default/keyboard
# and reads XKB_DEFAULT_* from its environment file instead, so we carry the
# layout chosen in the installer over to labwc.
if [ -r /etc/default/keyboard ]; then
  XKBLAYOUT=""; XKBVARIANT=""; XKBMODEL=""; XKBOPTIONS=""
  . /etc/default/keyboard
  if [ -n "$XKBLAYOUT" ]; then
    echo "XKB_DEFAULT_LAYOUT=$XKBLAYOUT" >> /home/tooloop/.config/labwc/environment
    [ -n "$XKBVARIANT" ] && echo "XKB_DEFAULT_VARIANT=$XKBVARIANT" >> /home/tooloop/.config/labwc/environment
    [ -n "$XKBMODEL" ] && echo "XKB_DEFAULT_MODEL=$XKBMODEL" >> /home/tooloop/.config/labwc/environment
    [ -n "$XKBOPTIONS" ] && echo "XKB_DEFAULT_OPTIONS=$XKBOPTIONS" >> /home/tooloop/.config/labwc/environment
  fi
fi

# Copy Openbox menu icons
mkdir -p /home/tooloop/.config/openbox-menu-icons
cp -R "$SCRIPT_PATH"/files/openbox-menu-icons/* /home/tooloop/.config/openbox-menu-icons/

# Copy Foot config
mkdir -p /home/tooloop/.config/foot
cp -R "$SCRIPT_PATH"/files/foot/* /home/tooloop/.config/foot/

# Copy GTK config
mkdir -p /home/tooloop/.config/gtk-3.0
cp -R "$SCRIPT_PATH"/files/gtk-3.0/* /home/tooloop/.config/gtk-3.0/

# Copy Clear Sans font
cp -R "$SCRIPT_PATH"/files/clearsans /usr/share/fonts/truetype

# Copy scripts
mkdir -p /opt/tooloop
cp -R "$SCRIPT_PATH"/files/scripts /opt/tooloop
chmod +x /opt/tooloop/scripts/*

# Chromium managed policy, applies to every profile (incl. the temp profiles
# of the menu browser and the control center) and survives Chromium updates.
# Replaces the per-launch flags --disable-features=Translate,Infobars and
# --no-default-browser-check, which are unreliable / partly removed in newer
# Chromium versions.
# Chromium reads managed policies from /etc/chromium/policies, but Ubuntu's
# chromium-browser (the snap wrapper we install) looks in
# /etc/chromium-browser/policies instead (historically grown, see
# https://www.chromium.org/administrators/linux-quick-start); some snap
# versions additionally honor /var/snap/chromium/current/policies. Install
# the same file to all three locations. Verify in the VM via chrome://policy.
POLICY_CONTENT=$(cat <<'EOJ'
{
  "TranslateEnabled": false,
  "DefaultBrowserSettingEnabled": false,
  "PromotionalTabsEnabled": false,
  "MetricsReportingEnabled": false,
  "CrashReportingEnabled": false,
  "SyncDisabled": true,
  "BrowserSignin": 0,
  "RestoreOnStartup": 5,
  "DefaultSearchProviderEnabled": true,
  "DefaultSearchProviderName": "DuckDuckGo",
  "DefaultSearchProviderSearchURL": "https://duckduckgo.com/?q={searchTerms}",
  "DefaultSearchProviderSuggestURL": "https://duckduckgo.com/ac/?q={searchTerms}&type=list",
  "NewTabPageLocation": "about:blank"
}
EOJ
)
for policy_dir in /etc/chromium/policies/managed /etc/chromium-browser/policies/managed /var/snap/chromium/current/policies/managed; do
  mkdir -p "$policy_dir"
  echo "$POLICY_CONTENT" > "$policy_dir/tooloop.json"
  chmod 0644 "$policy_dir/tooloop.json"
done

# Get control center
git clone --branch 26.04 https://github.com/tooloop/Tooloop-Control.git /opt/tooloop/control-center

# Install dependencies
/bin/bash /opt/tooloop/control-center/install.sh

# Create a systemd service for control center
# Runs as a root system service. Systemd units see no PAM/profile environment,
# so the wayland session variables come from /etc/default/tooloop; the
# controllers additionally wrap calls with their own env as a fallback.
echo "XDG_RUNTIME_DIR=/run/user/$(id -u tooloop)" >/etc/default/tooloop
echo "WAYLAND_DISPLAY=wayland-0" >>/etc/default/tooloop
mkdir -p /usr/lib/systemd/system/
cat > /usr/lib/systemd/system/tooloop-control.service <<EOF
[Unit]
Description=Tooloop control center
After=network.target

[Service]
EnvironmentFile=/etc/default/tooloop
ExecStart=/opt/tooloop/control-center/venv/bin/python /opt/tooloop/control-center/app.py
Restart=always

[Install]
WantedBy=graphical.target
EOF

# Enable and start the service
systemctl enable tooloop-control
systemctl start tooloop-control

# Create a systemd target for the wayland session
# is started by the labwc autostart script
mkdir -p /usr/lib/systemd/user
cat > /usr/lib/systemd/user/wayland-session.target <<EOF
[Unit]
Description=Wayland session
BindsTo=graphical-session.target
EOF

# Create a systemd service for the VNC server
# Password auth needs a TLS certificate - we generate a self-signed one.
cat > /usr/lib/systemd/user/wayvnc.service <<EOF
[Unit]
Description=wayvnc screen sharing service

[Service]
Type=simple
ExecStart=/usr/bin/wayvnc 0.0.0.0 5900
Restart=always

[Install]
WantedBy=wayland-session.target
EOF

# Prepare the wayvnc config: port 5900, user/password auth like the old
# x11vnc -passwd setup, self-signed TLS certificate for encryption
mkdir -p /home/tooloop/.config/wayvnc
openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout /home/tooloop/.config/wayvnc/tls_key.pem \
  -out /home/tooloop/.config/wayvnc/tls_cert.pem \
  -days 3650 -subj "/CN=tooloop" >/dev/null 2>&1
cat > /home/tooloop/.config/wayvnc/config <<EOF
address=0.0.0.0
port=5900
enable_auth=true
username=tooloop
password=tooloop
private_key_file=/home/tooloop/.config/wayvnc/tls_key.pem
certificate_file=/home/tooloop/.config/wayvnc/tls_cert.pem
EOF


# Create a cronjob to take a screenshot every minute (but disable it by default)
# and one to clean up screenshots every day at 00:00
# The screenshot script sets its own wayland session environment.
if ! crontab -u tooloop -l | grep -q tooloop-screenshot; then
  (crontab -u tooloop -l ; echo "# * * * * * /opt/tooloop/scripts/tooloop-screenshot") | crontab -u tooloop -
  (crontab -u tooloop -l ; echo "0 0 * * * /opt/tooloop/scripts/tooloop-screenshots-clean") | crontab -u tooloop -
fi


# Make various devices accessable to the tooloop user
# - Enttec USB DMX: ATTRS{idVendor}=="0403", ATTRS{idProduct}=="6001"
usermod -aG tty tooloop
usermod -aG dialout tooloop
cat > /etc/udev/rules.d/75-permissions-enttec.rules <<EOF
SUBSYSTEM=="usb", ACTION=="add|change", ATTRS{idVendor}=="0403", ATTRS{idProduct}=="6001", MODE="0666"
EOF

# Create local deb repository
mkdir -p /assets/packages/media/
mkdir -p /assets/packages/conf/
cat > /assets/packages/conf/distributions <<EOF
Origin: Tooloop_Local_Repo
Label: Tooloop_Local_Repo
Codename: resolute
Architectures: amd64
Components: main
Description: Local repository for Tooloop presentations and addons
EOF

# Add to apt sources (deb822 format, as recommended by `apt modernize-sources`).
# Suites "./" marks a flat repository without components; "Trusted: yes" is
# the deb822 replacement for the old "[allow-insecure=yes]" option and also
# covers it (it implies allow-insecure, allow-weak, allow-downgrade).
cat > /etc/apt/sources.list.d/tooloop-packages.sources <<EOF
Types: deb
URIs: file:/assets/packages
Suites: ./
Trusted: yes
EOF

# Stop apt from removing empty folders when uninstalling stuff
touch /assets/data/.keep
touch /assets/presentation/.keep
touch /opt/tooloop/control-center/installed_app/.keep

# Get bundled packages
# TODO: download release from github
# https://github.com/Tooloop/Tooloop-Packages/issues/2
git clone --branch 26.04 https://github.com/Tooloop/Tooloop-Packages.git /home/tooloop/Tooloop-Packages
cd /home/tooloop/Tooloop-Packages
./build.sh
./deploy.sh

# Install Onboarding App
apt install -y --allow-unauthenticated tooloop-onboarding

# Chown things to the tooloop user
chown -R tooloop:tooloop /assets/
chown -R tooloop:tooloop /home/tooloop/
chown -R tooloop:tooloop /opt/tooloop/

# Configure samba so we can see the assets and home folders on a Macs Finder
# (replacement for netatalk/afp - Apple has deprecated the Apple Filing Protocol)
cat >/etc/samba/smb.conf <<EOF
[Global]
   server role = standalone server
   server min protocol = SMB2

   # workgroup / netbios name for windows clients (nmbd)
   workgroup = WORKGROUP

   # Apple client compatibility (metadata, resource forks)
   vfs objects = fruit streams_xattr
   fruit:metadata = stream
   fruit:model = MacSamba

[Assets]
   path = /assets
   browseable = yes
   writable = yes
EOF

# Samba has its own password database, system passwords are not used.
# Register the tooloop user (same password pattern as the rest of the box).
# pdbedit -L lists registered users, guarding against reinstall runs.
if ! pdbedit -L 2>/dev/null | grep -q '^tooloop:'; then
  printf 'tooloop\ntooloop\n' | smbpasswd -a -s tooloop
fi

# File sharing for macOS (avahi/mDNS), Windows Explorer network discovery
# (wsdd-server — Debian split wsdd into a client-only 'wsdd' package without
# a service and 'wsdd-server' providing wsdd-server.service),
# legacy \\hostname resolution (nmbd), and plain UNC paths
systemctl enable --now smbd nmbd wsdd-server

# Publish services over Avahi/Bonjour
cp /usr/share/doc/avahi-daemon/examples/sftp-ssh.service /etc/avahi/services
cp /usr/share/doc/avahi-daemon/examples/ssh.service /etc/avahi/services

cat > /etc/avahi/services/smb.service <<EOF
<?xml version="1.0" standalone='no'?>
<!DOCTYPE service-group SYSTEM "avahi-service.dtd">
<service-group>
 <name replace-wildcards="yes">%h</name>
 <service>
 <type>_smb._tcp</type>
 <port>445</port>
 </service>
</service-group>
EOF

cat > /etc/avahi/services/vnc.service <<EOF
<?xml version="1.0" standalone='no'?><!--*-nxml-*-->
<!DOCTYPE service-group SYSTEM "avahi-service.dtd">
<service-group>
 <name replace-wildcards="yes">%h</name>
 <service>
 <type>_rfb._tcp</type>
 <port>5900</port>
 </service>
</service-group>
EOF

# Enable wake on lan for all ethernet interfaces
for i in $(ls /sys/class/net/ | grep en)
do
    netplan set network.ethernets.$i.wakeonlan=true
done

echo " "
echo " "
echo "┏━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┓"
echo "┃                                       ┃"
echo "┃  Done                                 ┃"
echo "┃                                       ┃"
echo "┗━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┛"
echo " "
echo " "

sleep 1

echo "We will reboot now into your Tooloop OS installation."
echo "Enjoy ;-)"

sleep 5

reboot
