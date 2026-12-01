#!/usr/bin/env bash
# ============================================================
#  Snok-Converter — System-Wide Installer
#  Installs to /usr/share/snok-converter/ for all users
#  Usage: sudo bash install.sh
#  Or:    curl -fsSL https://raw.githubusercontent.com/SnokOS/snok-converter/main/install.sh | sudo bash
# ============================================================
set -euo pipefail

# ---------- Root check ----------
if [[ $EUID -ne 0 ]]; then
    echo "❌ This script must be run as root."
    echo "   Usage: sudo bash $0"
    exit 1
fi

# ---------- Paths ----------
SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
DEST="/usr/share/snok-converter"
REPO_RAW="https://raw.githubusercontent.com/SnokOS/snok-converter/main"

# ---------- Distribution detection ----------
DISTRO=""; VERSION=""
if [[ -f /etc/os-release ]]; then
    . /etc/os-release
    DISTRO="${ID,,}"; VERSION="${VERSION_ID:-}"
elif [[ -f /etc/arch-release ]]; then DISTRO="arch"
elif [[ -f /etc/debian_version ]]; then
    DISTRO="debian"; VERSION="$(cat /etc/debian_version)"
fi

case "$DISTRO" in
    ubuntu|debian|linuxmint|pop|zorin|kali|elementary|mx|neon)
        FAMILY="debian" ;;
    arch|manjaro|endeavouros|garuda|artix)
        FAMILY="arch" ;;
    fedora|rhel|centos|rocky|almalinux)
        FAMILY="redhat" ;;
    opensuse*|suse*|sles)
        FAMILY="suse" ;;
    *)
        echo "⚠️  Unknown distribution ($DISTRO) — falling back to apt"
        FAMILY="debian"
        ;;
esac

echo "==============================================="
echo " Snok-Converter Installer"
echo " Distribution: $DISTRO $VERSION  (family: $FAMILY)"
echo "==============================================="
echo ""

# ---------- Download missing files from GitHub ----------
download_missing() {
    local need_download=0
    for f in config.json snok-convert.py snok-settings.py; do
        if [[ ! -f "$SRC_DIR/$f" ]]; then
            need_download=1
            break
        fi
    done
    if [[ $need_download -eq 1 ]]; then
        echo "⬇️  Some files are missing — downloading from GitHub…"
        if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
            echo "❌ curl or wget is required for downloading"
            exit 1
        fi
        for f in config.json snok-convert.py snok-settings.py; do
            if [[ ! -f "$SRC_DIR/$f" ]]; then
                echo "  ⏳ Downloading $f…"
                if command -v curl >/dev/null 2>&1; then
                    curl -fsSL "$REPO_RAW/$f" -o "$SRC_DIR/$f" || {
                        echo "❌ Failed to download $f"; exit 1;
                    }
                else
                    wget -q "$REPO_RAW/$f" -O "$SRC_DIR/$f" || {
                        echo "❌ Failed to download $f"; exit 1;
                    }
                fi
            fi
        done
        echo "✅ All required files downloaded."
        echo ""
    fi
}

download_missing

# ---------- Install dependencies ----------
echo "📦 Installing dependencies…"

install_debian() {
    apt-get update || true
    
    # 1. Force install core Python, PolicyKit, and ImageMagick packages
    echo "  ⏳ Forcing installation of core Python, PolicyKit, and ImageMagick packages…"
    apt-get install -y python3-pil pkexec polkitd imagemagick imagemagick-7-common || true

    # 2. Install the rest of the multimedia and document dependencies
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        python3 python3-gi gir1.2-gtk-3.0 \
        ffmpeg librsvg2-bin potrace poppler-utils \
        pandoc libreoffice-writer libreoffice-calc libreoffice-impress \
        libheif-examples libavif-bin webp libimage-exiftool-perl \
        python3-docx python3-odf python3-openpyxl python3-pip \
        zenity wget curl || true
    
    # 3. Verify ImageMagick 'magick' command, create symlink fallback if missing
    if ! command -v magick >/dev/null 2>&1; then
        echo "  ⚠️  'magick' command not found. Attempting to create symlink from 'convert'…"
        if command -v convert >/dev/null 2>&1; then
            ln -sf "$(command -v convert)" /usr/local/bin/magick
            echo "  ✓ Symlink created: /usr/local/bin/magick -> $(command -v convert)"
        else
            echo "  ❌ Neither 'magick' nor 'convert' found. ImageMagick installation may have failed."
        fi
    fi
    
    # Double check if PIL is installed via python (fallback)
    if ! python3 -c "import PIL" 2>/dev/null; then
        echo "  ⏳ Installing Pillow via pip3 as a fallback…"
        pip3 install --break-system-packages Pillow || true
    fi

    # Install Python packages not available in standard apt repos
    if command -v pip3 >/dev/null 2>&1; then
        pip3 install --break-system-packages python-pptx pdf2docx || true
    fi

    # Install svgo via npm
    if ! command -v svgo >/dev/null 2>&1; then
        echo "  ⏳ Installing svgo via npm…"
        apt-get install -y nodejs npm >/dev/null 2>&1 || true
        npm install -g svgo >/dev/null 2>&1 || echo "  ⚠️  svgo not available"
    fi
}

install_arch() {
    pacman -Sy --noconfirm --needed \
        python python-gobject python-pillow gtk3 \
        imagemagick ffmpeg librsvg potrace poppler pandoc \
        libreoffice-fresh libheif libavif libwebp perl-image-exiftool \
        python-docx python-odf python-pptx python-openpyxl \
        polkit zenity wget curl nodejs npm || true
    if ! python3 -c "import PIL" 2>/dev/null; then
        pip3 install --break-system-packages Pillow || true
    fi
    command -v svgo >/dev/null 2>&1 || \
        npm install -g svgo >/dev/null 2>&1 || \
        echo "  ⚠️  svgo not available"
}

install_redhat() {
    dnf install -y --skip-unavailable \
        python3 python3-gobject python3-pillow gtk3 \
        ImageMagick ffmpeg librsvg2-tools potrace poppler-utils \
        pandoc libreoffice-writer libreoffice-calc libreoffice-impress \
        libheif libavif-tools libwebp-tools perl-Image-ExifTool \
        python3-docx python3-odfpy python3-pptx python3-openpyxl \
        polkit zenity wget curl nodejs npm || true
    if ! python3 -c "import PIL" 2>/dev/null; then
        pip3 install --break-system-packages Pillow || true
    fi
    command -v svgo >/dev/null 2>&1 || \
        npm install -g svgo >/dev/null 2>&1 || true
}

install_suse() {
    zypper --non-interactive install -y \
        python3 python3-gobject python3-Pillow gtk3 \
        ImageMagick ffmpeg librsvg-tools potrace poppler-tools \
        pandoc libreoffice-writer libreoffice-calc libreoffice-impress \
        libheif-tools libavif-tools libwebp-tools perl-Image-ExifTool \
        python3-docx python3-odfpy python3-pptx python3-openpyxl \
        polkit zenity wget curl nodejs npm || true
    if ! python3 -c "import PIL" 2>/dev/null; then
        pip3 install --break-system-packages Pillow || true
    fi
    command -v svgo >/dev/null 2>&1 || \
        npm install -g svgo >/dev/null 2>&1 || true
}

case "$FAMILY" in
    debian) install_debian ;;
    arch)   install_arch ;;
    redhat) install_redhat ;;
    suse)   install_suse ;;
esac

echo "✅ Dependencies ready."
echo ""

# ---------- Copy application files ----------
mkdir -p "$DEST"
echo "📁 Copying files to $DEST…"
for f in snok-convert.py snok-settings.py config.json; do
    if [[ -f "$SRC_DIR/$f" ]]; then
        install -m 0644 "$SRC_DIR/$f" "$DEST/$f"
        echo "  ✓ $f"
    else
        echo "  ⚠️  $f missing — skipped"
    fi
done
chmod 0755 "$DEST/snok-convert.py" "$DEST/snok-settings.py"

# ---------- Create wrappers in /usr/bin ----------
echo "🔗 Creating launchers in /usr/bin…"

cat > /usr/bin/snok-settings <<'EOF'
#!/bin/bash
LOG="/tmp/snok-settings.log"
: > "$LOG"
if ! /usr/bin/python3 -c "import gi; gi.require_version('Gtk','3.0')" 2>>"$LOG"; then
    MSG="GTK/PyGObject is not installed. Please install python3-gi and gir1.2-gtk-3.0"
    command -v zenity >/dev/null && zenity --error --text="$MSG" \
        --title="Snok-Converter" 2>/dev/null
    echo "ERROR: GTK missing" >> "$LOG"
    exit 1
fi
exec /usr/bin/python3 /usr/share/snok-converter/snok-settings.py "$@" \
    >>"$LOG" 2>&1
EOF
chmod 0755 /usr/bin/snok-settings

cat > /usr/bin/snok-convert <<'EOF'
#!/bin/bash
LOG="/tmp/snok-convert.log"
: > "$LOG"
if ! /usr/bin/python3 -c "import gi; gi.require_version('Gtk','3.0')" 2>>"$LOG"; then
    MSG="GTK/PyGObject is not installed. Please install python3-gi and gir1.2-gtk-3.0"
    command -v zenity >/dev/null && zenity --error --text="$MSG" \
        --title="Snok-Converter" 2>/dev/null
    exit 1
fi
exec /usr/bin/python3 /usr/share/snok-converter/snok-convert.py "$@" \
    >>"$LOG" 2>&1
EOF
chmod 0755 /usr/bin/snok-convert

# ---------- Install icon ----------
echo "🎨 Installing icon…"
for SZ in 256 128 64 48 32; do
    mkdir -p "/usr/share/icons/hicolor/${SZ}x${SZ}/apps"
done

if wget -q -O "/tmp/snok-icon.png" \
    "https://avatars.githubusercontent.com/u/135407673?v=4" 2>/dev/null; then
    for SZ in 256 128 64 48 32; do
        cp "/tmp/snok-icon.png" \
           "/usr/share/icons/hicolor/${SZ}x${SZ}/apps/snok-converter.png"
    done
    rm -f /tmp/snok-icon.png
    echo "  ✓ Icon installed"
else
    echo "  ⚠️  Failed to download icon (check your connection)"
fi
gtk-update-icon-cache -f /usr/share/icons/hicolor/ 2>/dev/null || true

# ---------- Desktop entries ----------
echo "📝 Creating .desktop files…"

cat > /usr/share/applications/snok-converter-settings.desktop <<'EOF'
[Desktop Entry]
Type=Application
Version=1.5
Name=Snok-Converter Settings
GenericName=File Converter Settings
Comment=Configure Snok-Converter formats and behavior
Exec=/usr/bin/snok-settings
TryExec=/usr/bin/snok-settings
Icon=snok-converter
Terminal=false
StartupNotify=true
Categories=XFCE;Settings;X-XFCE-SettingsDialog;Utility;
Keywords=convert;settings;snok;
EOF
chmod 0644 /usr/share/applications/snok-converter-settings.desktop

cat > /usr/share/applications/snok-converter.desktop <<'EOF'
[Desktop Entry]
Type=Application
Version=1.5
Name=Snok-Converter
Comment=Convert files to another format
Exec=/usr/bin/snok-convert %F
TryExec=/usr/bin/snok-convert
Icon=snok-converter
Terminal=false
StartupNotify=true
Categories=Utility;FileTools;
MimeType=image/png;image/jpeg;image/webp;image/svg+xml;image/avif;image/heic;image/tiff;image/bmp;image/gif;video/mp4;video/x-matroska;video/webm;video/x-msvideo;video/quicktime;audio/mpeg;audio/flac;audio/ogg;audio/x-wav;audio/aac;audio/opus;application/pdf;application/msword;application/vnd.openxmlformats-officedocument.wordprocessingml.document;application/vnd.oasis.opendocument.text;application/vnd.ms-excel;application/vnd.openxmlformats-officedocument.spreadsheetml.sheet;application/vnd.ms-powerpoint;application/vnd.openxmlformats-officedocument.presentationml.presentation;text/plain;text/markdown;text/html;
EOF
chmod 0644 /usr/share/applications/snok-converter.desktop

update-desktop-database /usr/share/applications 2>/dev/null || true
update-mime-database /usr/share/mime 2>/dev/null || true

# ---------- User config + Thunar custom actions ----------
REAL_USER="${SUDO_USER:-}"
if [[ -n "$REAL_USER" && "$REAL_USER" != "root" ]]; then
    REAL_HOME=$(getent passwd "$REAL_USER" | cut -d: -f6)
    if [[ -n "$REAL_HOME" && -d "$REAL_HOME" ]]; then
        # Copy config.json
        mkdir -p "$REAL_HOME/.config/snok-converter"
        if [[ ! -f "$REAL_HOME/.config/snok-converter/config.json" ]]; then
            cp "$DEST/config.json" \
               "$REAL_HOME/.config/snok-converter/config.json"
            chown -R "$REAL_USER:$REAL_USER" \
                  "$REAL_HOME/.config/snok-converter"
            echo "  ✓ config.json copied to $REAL_USER"
        fi

        # --- DIRECTLY WRITE uca.xml ---
        echo "🔗 Adding Thunar custom actions for $REAL_USER…"
        THUNAR_DIR="$REAL_HOME/.config/Thunar"
        mkdir -p "$THUNAR_DIR"
        chown "$REAL_USER:$REAL_USER" "$THUNAR_DIR"
        
        UCA_FILE="$THUNAR_DIR/uca.xml"
        
        if [[ -f "$UCA_FILE" ]]; then
            cp "$UCA_FILE" "${UCA_FILE}.bak"
        fi

        cat > "$UCA_FILE" <<'XMLEOF'
<?xml encoding="UTF-8" version="1.0"?>
<actions>
  <!-- Snok-Converter Action -->
  <action>
    <icon>snok-converter</icon>
    <name>Snok-Converter</name>
    <unique-id>snok-converter-001</unique-id>
    <command>/usr/bin/snok-convert %F</command>
    <description>Convert files via Snok-Converter</description>
    <patterns>*</patterns>
    <startup-notify/>
    <directories/>
    <audio-files/>
    <image-files/>
    <other-files/>
    <text-files/>
    <video-files/>
  </action>
  
  <!-- Open as Root Action -->
  <action>
    <icon>dialog-password</icon>
    <name>Open as Root</name>
    <unique-id>thunar-open-as-root-002</unique-id>
    <command>pkexec env DISPLAY=$DISPLAY XAUTHORITY=$XAUTHORITY thunar %f</command>
    <description>Open the selected directory with root privileges</description>
    <patterns>*</patterns>
    <startup-notify/>
    <directories/>
  </action>
</actions>
XMLEOF

        chown "$REAL_USER:$REAL_USER" "$UCA_FILE"
        echo "  ✓ Thunar custom actions file created (Snok-Converter & Open as Root)"
    fi
fi

# ---------- Summary ----------
echo ""
echo "==============================================="
echo " ✅ Installation completed successfully"
echo "==============================================="
echo ""
echo " 📂 Location:       $DEST"
echo " 🚀 Commands:       snok-settings  |  snok-convert"
echo " ⚙️  Settings:       Settings Manager → Snok-Converter Settings"
echo ""
echo " 🔄 To activate Thunar immediately, run:"
echo "    pkill -if thunar && thunar &"
echo ""
echo " 📋 Logs:"
echo "    /tmp/snok-settings.log"
echo "    /tmp/snok-convert.log"
echo ""