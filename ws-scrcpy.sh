#!/bin/bash

#==============================================================================
# Script: setup-ws-scrcpy.sh
# Deskripsi: Setup otomatis ws-scrcpy dengan Node.js 20.19.1 + systemd service
# Usage: 
# 1. chmod +x ws-scrcpy.sh 
# 2. sudo visudo 
# 3. Add "me ALL=(ALL) NOPASSWD: /home/me/installersh/monitor.sh, /home/me/installersh/ws-scrcpy.sh "
# 4. ./ws-scrcpy.sh
#==============================================================================

set -e  # Exit on error

# Warna untuk output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Variabel konfigurasi
REPO_URL="https://gitlab.com/wahyusnjy/ws-scrcpy-3.3.3"
REPO_NAME="ws-scrcpy-3.3.3"
NODE_VERSION="20.19.1"
SERVICE_NAME="phone-scrcpy"  # Default, bisa diubah ke "phone-scrcpy"
USERNAME="${SUDO_USER:-$(whoami)}"
HOME_DIR="/home/$USERNAME"
PROJECT_PATH="$HOME_DIR/$REPO_NAME"
NODE_PATH="$HOME_DIR/.nvm/versions/node/v$NODE_VERSION/bin/node"

#==============================================================================
# Fungsi Helper
#==============================================================================

log_info()    { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[✓]${NC} $1"; }
log_warn()    { echo -e "${YELLOW}[!]${NC} $1"; }
log_error()   { echo -e "${RED}[✗]${NC} $1"; }

# check_sudo() {
#     if [[ $EUID -ne 0 ]]; then
#         log_error "Script harus dijalankan dengan sudo!"
#         echo "Usage: sudo $0"
#         exit 1
#     fi
# }

check_command() {
    if ! command -v "$1" &> /dev/null; then
        log_error "$1 tidak ditemukan. Silakan install dulu: $2"
        exit 1
    fi
}

#==============================================================================
# Step 1: Clone Repository
#==============================================================================

step_clone_repo() {
    log_info "Step 1: Cloning repository..."
    
    if [[ -d "$PROJECT_PATH" ]]; then
        log_warn "Folder $PROJECT_PATH sudah ada."
        read -p "Apakah ingin menghapus dan clone ulang? (y/n): " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            rm -rf "${PROJECT_PATH:?}/"
            log_info "Mengclone repository..."
            git clone "$REPO_URL" "$PROJECT_PATH"
        else
            log_info "Melanjutkan dengan folder yang sudah ada."
        fi
    else
        git clone "$REPO_URL" "$PROJECT_PATH"
    fi
    log_success "Clone repository selesai."
}

#==============================================================================
# Step 2: Setup NVM & Node.js 20.19.1 (User Mode)
#==============================================================================

step_setup_nvm_node() {
    log_info "Step 2: Memeriksa Node.js..."

    # 1. Cek apakah node global sudah terpasang dan versinya cocok
    if command -v node >/dev/null 2>&1; then
        CURRENT_VERSION=$(node -v | sed 's/v//') # Menghapus huruf 'v' di depan (misal v20.19.1 jadi 20.19.1)
        TARGET_VERSION=$(echo "$NODE_VERSION" | sed 's/v//')

        if [[ "$CURRENT_VERSION" == "$TARGET_VERSION" ]]; then
            log_success "Node.js v$NODE_VERSION sudah terpasang global di $(which node). Melewati setup NVM."
            return 0
        fi
    fi

    log_warn "Node.js v$NODE_VERSION belum terpasang atau versi tidak cocok. Memulai setup NVM Global-style..."
    export NVM_DIR="/opt/nvm"

    # 2. Buat folder NVM jika belum ada
    if [ ! -d "$NVM_DIR" ]; then
        sudo mkdir -p "$NVM_DIR"
        sudo chown "$USER:$USER" "$NVM_DIR"
        log_warn "Mengunduh NVM ke $NVM_DIR..."
        curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.1/install.sh | bash
    fi

    # 3. Load NVM ke sesi skrip ini
    [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"

    log_info "Memasang Node.js v$NODE_VERSION via NVM..."
    nvm install "$NODE_VERSION"
    
    # 4. Membuat symlink untuk systemd & sudo
    log_info "Membuat symlink ke /usr/bin..."
    sudo ln -sf "$NVM_DIR/versions/node/v$NODE_VERSION/bin/node" /usr/bin/node
    sudo ln -sf "$NVM_DIR/versions/node/v$NODE_VERSION/bin/npm" /usr/bin/npm
    
    log_success "Node $(node -v) berhasil dikonfigurasi ke /usr/bin/node"
}

#==============================================================================
# Step 3: Masuk ke directory project
#==============================================================================

step_cd_project() {
    log_info "Step 3: Masuk ke directory project..."
    if [[ ! -d "$PROJECT_PATH" ]]; then
        log_error "Directory $PROJECT_PATH tidak ditemukan!"
        exit 1
    fi
    log_success "Siap di $PROJECT_PATH"
}

#==============================================================================
# Step 4: NPM Install & Run (Pure User Mode)
#==============================================================================

step_npm_build() {
    log_info "Step 4: Menyiapkan project..."

    # Masuk ke folder project terlebih dahulu
    cd "$PROJECT_PATH" || { log_error "Folder project tidak ditemukan!"; exit 1; }

    # 1. Cek apakah Node.js yang aktif saat ini sudah sesuai versi target
    TARGET_VERSION=$(echo "$NODE_VERSION" | sed 's/v//')
    CURRENT_VERSION=""
    
    if command -v node >/dev/null 2>&1; then
        CURRENT_VERSION=$(node -v | sed 's/v//')
    fi

    # 2. Jika versi belum sesuai, coba load NVM (/opt/nvm) sebagai cadangan
    if [[ "$CURRENT_VERSION" != "$TARGET_VERSION" ]]; then
        log_warn "Node global tidak sesuai. Mencoba memuat NVM dari /opt/nvm..."
        export NVM_DIR="/opt/nvm"
        
        if [ -s "$NVM_DIR/nvm.sh" ]; then
            source "$NVM_DIR/nvm.sh"
            nvm use "$NODE_VERSION" > /dev/null 2>&1
            CURRENT_VERSION=$(node -v | sed 's/v//')
        fi
    fi

    # 3. Validasi akhir sebelum eksekusi npm
    if [[ "$CURRENT_VERSION" != "$TARGET_VERSION" ]]; then
        log_error "Gagal menemukan Node.js v$NODE_VERSION (Aktif: v$CURRENT_VERSION)."
        log_error "Silakan periksa kembali instalasi pada Step 2."
        exit 1
    fi

    log_success "Node.js aktif digunakan: v$CURRENT_VERSION"

    # 4. Jalankan build/install menggunakan command npm yang tersedia
    log_info "Menjalankan npm install..."
    npm install

    log_info "Menjalankan npm run dist..."
    npm run dist

    if [ $? -eq 0 ]; then
        log_success "Build Berhasil!"
    else
        log_error "Build Gagal!"
        exit 1
    fi
}

#==============================================================================
# Step 5: Setup systemd service
#==============================================================================

step_setup_systemd() {
    log_info "Step 5: Konfigurasi systemd service..."
    
    # Tentukan nama service (pakai yang lama kalau sudah ada, atau default)
    if systemctl list-unit-files | grep -q "ws-scrcpy.service"; then
        CURRENT_SERVICE="ws-scrcpy"
    elif systemctl list-unit-files | grep -q "phone-scrcpy.service"; then
        CURRENT_SERVICE="phone-scrcpy"
    else
        CURRENT_SERVICE="$SERVICE_NAME"
    fi
    
    SERVICE_FILE="/etc/systemd/system/$CURRENT_SERVICE.service"
    log_info "Menulis konfigurasi ke $SERVICE_FILE..."

    # Gunakan sudo tee untuk menulis file tanpa buka editor
    cat <<EOF | sudo tee "$SERVICE_FILE" > /dev/null
[Unit]
Description=WebSocket Server for scrcpy
After=network.target

[Service]
User=$USERNAME
Group=$(id -gn $USERNAME)
WorkingDirectory=$PROJECT_PATH/dist
ExecStart=$NODE_PATH $PROJECT_PATH/dist/index.js
Restart=always
RestartSec=5
Environment=PATH=/usr/local/bin:/usr/bin:/bin
Environment=NODE_ENV=production

[Install]
WantedBy=multi-user.target
EOF

    log_success "Service $CURRENT_SERVICE berhasil dikonfigurasi secara otomatis."
}

#==============================================================================
# Step 6: daemon-reload
#==============================================================================

step_daemon_reload() {
    log_info "Step 6: Running systemctl daemon-reload..."
    sudo systemctl daemon-reload
    log_success "Daemon reload selesai."
}

#==============================================================================
# Step 7: Reset & Push devices + restart service
#==============================================================================

step_device_scripts() {
    log_info "Step 7: Menjalankan reset & push scripts..."
    
    cd "$PROJECT_PATH"
    
    # Coba jalankan reset-all-devices.sh
    if [[ -x "./reset-all-devices.sh" ]]; then
        log_info "Menjalankan ./reset-all-devices.sh..."
        if ! sudo -u "$USERNAME" -i bash -c "cd \"$PROJECT_PATH\" && ./reset-all-devices.sh"; then
            log_warn "reset-all-devices.sh gagal atau tidak berhasil. Lanjutkan..."
        fi
    else
        log_warn "./reset-all-devices.sh tidak ditemukan atau tidak executable."
    fi
    
    # Coba jalankan push-jar-all-devices.sh
    if [[ -x "./push-jar-all-devices.sh" ]]; then
        log_info "Menjalankan ./push-jar-all-devices.sh..."
        if ! sudo -u "$USERNAME" -i bash -c "cd \"$PROJECT_PATH\" && ./push-jar-all-devices.sh"; then
            log_warn "push-jar-all-devices.sh gagal atau tidak berhasil. Lanjutkan..."
        fi
    else
        log_warn "./push-jar-all-devices.sh tidak ditemukan atau tidak executable."
    fi
    
    # Restart service
    FINAL_SERVICE=""
    if systemctl list-unit-files | grep -q "ws-scrcpy.service"; then
        FINAL_SERVICE="ws-scrcpy"
    elif systemctl list-unit-files | grep -q "phone-scrcpy.service"; then
        FINAL_SERVICE="phone-scrcpy"
    fi
    
    if [[ -n "$FINAL_SERVICE" ]]; then
        log_info "Restarting service $FINAL_SERVICE..."
        sudo systemctl restart "$FINAL_SERVICE"
        
        # Tampilkan status
        echo ""
        log_info "Status service:"
        sudo systemctl status "$FINAL_SERVICE" --no-pager -l
    else
        log_warn "Tidak ditemukan service ws-scrcpy atau phone-scrcpy untuk direstart."
        log_info "Kamu bisa start manual nanti dengan: sudo systemctl start <nama-service>"
    fi
}

#==============================================================================
# Main Execution
#==============================================================================

main() {
    echo -e "${GREEN}========================================${NC}"
    echo -e "${GREEN}  Setup ws-scrcpy + systemd Service     ${NC}"
    echo -e "${GREEN}========================================${NC}"
    echo ""
    
    # check_sudo
    check_command "git" "apt install git"
    check_command "curl" "apt install curl"
    
    step_clone_repo
    step_setup_nvm_node
    step_cd_project
    step_npm_build
    step_setup_systemd
    step_daemon_reload
    step_device_scripts
    
    echo ""
    log_success "========================================"
    log_success "  Setup selesai! 🎉                    "
    log_success "========================================"
    echo ""
    log_info "Tips:"
    echo "  • Cek log service: sudo journalctl -u $SERVICE_NAME -f"
    echo "  • Enable auto-start: sudo systemctl enable $SERVICE_NAME"
    echo "  • Akses ws-scrcpy biasanya di http://localhost:8000"
    echo ""
}

# Jalankan main
main "$@"