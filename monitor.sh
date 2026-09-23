#!/bin/bash

#==============================================================================
# Script: setup-phone-monitor.sh
# Deskripsi: Setup otomatis Flask monitor untuk streaming ADB devices via ws-scrcpy
# Usage: 
# 1. chmod +x monitor.sh 
# 2. sudo visudo 
# 3. Add "me ALL=(ALL) NOPASSWD: /home/me/installersh/monitor.sh, /home/me/installersh/ws-scrcpy.sh"
# 4. ./monitor.sh
#==============================================================================

set -e

# Warna untuk output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# Variabel konfigurasi
USERNAME="${SUDO_USER:-$(whoami)}"
HOME_DIR="/home/$USERNAME"
MONITOR_DIR="$HOME_DIR/monitor"
SERVICE_NAME="phone-monitor"
SERVICE_FILE="/etc/systemd/system/$SERVICE_NAME.service"
PYTHON_FILE="$MONITOR_DIR/main.py"
JSON_FILE="$MONITOR_DIR/active_devices.json"

#==============================================================================
# Fungsi Helper (Output ke stderr agar tidak tertangkap $(...))
#==============================================================================

log_info()    { echo -e "${BLUE}[INFO]${NC} $1" >&2; }
log_success() { echo -e "${GREEN}[✓]${NC} $1" >&2; }
log_warn()    { echo -e "${YELLOW}[!]${NC} $1" >&2; }
log_error()   { echo -e "${RED}[✗]${NC} $1" >&2; }

# check_sudo() {
#     if [[ $EUID -ne 0 ]]; then
#         log_error "Script harus dijalankan dengan sudo!"
#         echo "Usage: sudo $0" >&2
#         exit 1
#     fi
# }

get_server_ip() {
    log_info "Mendeteksi IP address server..."
    
    local ip=""
    
    # Method 1: hostname -I
    for candidate in $(hostname -I 2>/dev/null | tr ' ' '\n'); do
        if [[ "$candidate" =~ ^(10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|192\.168\.) ]]; then
            ip="$candidate"
            break
        fi
    done
    
    # Method 2: Fallback ifconfig/ip
    if [[ -z "$ip" ]]; then
        if command -v ifconfig &> /dev/null; then
            ip=$(ifconfig 2>/dev/null | grep -Eo 'inet (addr:)?([0-9]+\.){3}[0-9]+' | \
                 grep -Eo '([0-9]+\.){3}[0-9]+' | \
                 grep -E '^(10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|192\.168\.)' | head -n1)
        elif command -v ip &> /dev/null; then
            ip=$(ip addr show 2>/dev/null | grep -Eo 'inet (addr:)?([0-9]+\.){3}[0-9]+' | \
                 grep -Eo '([0-9]+\.){3}[0-9]+' | \
                 grep -E '^(10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|192\.168\.)' | head -n1)
        fi
    fi
    
    # Fallback terakhir
    if [[ -z "$ip" ]]; then
        ip=$(hostname -I | awk '{print $1}' | tr -d ' ')
    fi
    
    if [[ -z "$ip" ]]; then
        log_error "Tidak dapat mendeteksi IP address server!"
        exit 1
    fi
    
    log_success "IP Address terdeteksi: $ip"
    echo "$ip"
}

#==============================================================================
# Step 1: Buat folder monitor
#==============================================================================

step_create_folder() {
    log_info "Step 1: Membuat folder monitor di $HOME_DIR..."
    if [[ ! -d "$MONITOR_DIR" ]]; then
        mkdir -p "$MONITOR_DIR"
        log_success "Folder $MONITOR_DIR dibuat."
    else
        log_warn "Folder $MONITOR_DIR sudah ada."
    fi
    # KUNCI: Pastikan user 'me' adalah pemilik folder ini agar Step 3 tidak denied
    sudo chown "$USERNAME:$USERNAME" "$MONITOR_DIR"
}

#==============================================================================
# Step 2: Install dependencies
#==============================================================================

step_install_deps() {
    log_info "Step 2: Installing dependencies..."
    
    if ! command -v ifconfig &> /dev/null && ! command -v ip &> /dev/null; then
        log_warn "ifconfig/ip tidak ditemukan. Installing net-tools..."
        apt-get update -qq && apt-get install -y -qq net-tools iproute2 >/dev/null 2>&1
        log_success "net-tools terinstall."
    fi
    
    if ! command -v pip3 &> /dev/null; then
        log_warn "pip3 tidak ditemukan. Installing python3-pip..."
        apt-get update -qq && apt-get install -y -qq python3-pip >/dev/null 2>&1
        log_success "python3-pip terinstall."
    fi
    
    log_info "Installing Flask dan Paramiko..."
    # pip3 install flask paramiko >/dev/null 2>&1 || true
    sudo apt install python3-flask python3-paramiko -y

    log_success "Flask dan Paramiko terinstall."
}

#==============================================================================
# Step 3: Buat main.py dengan IP bersih
#==============================================================================

step_create_main_py() {
    log_info "Step 3: Membuat file main.py..."
    
    # Ambil IP dan pastikan hanya berisi karakter IP valid
    SERVER_IP=$(get_server_ip | tr -d '[:space:]' | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}')
    
    if [[ -z "$SERVER_IP" ]]; then
        log_error "IP extraction failed. Cek fungsi get_server_ip."
        exit 1
    fi
    
    log_info "IP yang akan digunakan di main.py: $SERVER_IP"

    # PERBAIKAN UTAMA: Pake <<'PYTHON_EOF' (ada tanda kutip tunggal)
    sudo tee "$PYTHON_FILE" > /dev/null <<'PYTHON_EOF'
import paramiko
import json
from flask import Flask, render_template_string, redirect, url_for, request, jsonify

ip_address = "127.0.0.1"
user_ssh = "me"
password_ssh = "1"

def create_ssh_client(ip, user, password):
    ssh = paramiko.SSHClient()
    ssh.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    ssh.connect(ip, username=user, password=password, look_for_keys=False, allow_agent=False)
    return ssh

def get_active_adb_devices(ip, user, password, output_file="active_devices.json"):
    ssh = create_ssh_client(ip, user, password)
    stdin, stdout, stderr = ssh.exec_command("adb devices")
    output = stdout.read().decode().strip()
    ssh.close()

    # Bersihkan karakter newline bawaan ADB Windows/Linux
    output = output.replace('\r', '')
    devices = []
    lines = output.split("\n")[1:]
    for line in lines:
        parts = line.split()
        if len(parts) == 2 and parts[1] == "device":
            devices.append(parts[0].strip())

    data = {"active_devices": devices}
    with open(output_file, "w") as json_file:
        json.dump(data, json_file, indent=4)
    return data

app = Flask(__name__)

def load_devices_from_json(file="active_devices.json"):
    try:
        with open(file, "r") as json_file:
            data = json.load(json_file)
            return data.get("active_devices", [])
    except FileNotFoundError:
        return []

html_template = """
<!DOCTYPE html>
<html>
<head>
    <title>STREAMING ALL</title>
    <style>
        .iframe-container {
            display: flex;
            flex-wrap: wrap;
            gap: 10px;
        }
        .device-container {
            text-align: center;
            margin-bottom: 1px;
            margin-left: 25px;
        }
        iframe {
            width: 425px;
            height: 720px;
            border: none;
        }
        .btn-group {
            display: flex;
            justify-content: center;
            gap: 8px;
            margin-top: 6px;
        }
        .btn {
            padding: 6px 14px;
            border: none;
            border-radius: 5px;
            cursor: pointer;
            font-size: 13px;
            font-weight: bold;
        }
        .btn-refresh-iframe {
            background-color: #4CAF50;
            color: white;
        }
        .btn-refresh-iframe:hover {
            background-color: #45a049;
        }
        .btn-reconnect-adb {
            background-color: #2196F3;
            color: white;
        }
        .btn-reconnect-adb:hover {
            background-color: #1976D2;
        }
        .btn-reconnect-adb:disabled {
            background-color: #aaa;
            cursor: not-allowed;
        }
        .status-msg {
            font-size: 11px;
            margin-top: 4px;
            min-height: 16px;
            color: #555;
        }
    </style>
</head>
<body>
    <h1 style="text-align: center;">PB</h1>
    <div class="iframe-container">
        {% for device, url in devices_with_urls %}
        <div class="device-container">
            <h3>{{ device }}</h3>
            <iframe id="iframe-{{ loop.index }}" src="{{ url }}"></iframe>
            <div class="btn-group">
                <!-- Menggunakan data-attribute agar aman dari bentrok karakter string -->
                <button class="btn btn-refresh-iframe" data-target="iframe-{{ loop.index }}">
                    🔄 Refresh Stream
                </button>
                <button class="btn btn-reconnect-adb" 
                        data-udid="{{ device }}" 
                        data-iframe="iframe-{{ loop.index }}"
                        data-status="status-{{ loop.index }}">
                    📱 Reconnect ADB
                </button>
            </div>
            <div class="status-msg" id="status-{{ loop.index }}"></div>
        </div>
        {% endfor %}
    </div>

    <script>
        // Fungsi refresh iframe murni global
        function refreshIframe(iframeId) {
            const iframe = document.getElementById(iframeId);
            if (!iframe) return;
            const src = iframe.src;
            iframe.src = '';
            setTimeout(() => { iframe.src = src; }, 300);
        }

        // Handle click tombol Refresh
        document.querySelectorAll('.btn-refresh-iframe').forEach(button => {
            button.addEventListener('click', function() {
                const target = this.getAttribute('data-target');
                refreshIframe(target);
            });
        });

        // Handle click tombol Reconnect ADB (Aman dari spasi/karakter aneh device)
        document.querySelectorAll('.btn-reconnect-adb').forEach(button => {
            button.addEventListener('click', function() {
                const btn = this;
                const udid = btn.getAttribute('data-udid');
                const iframeId = btn.getAttribute('data-iframe');
                const statusId = btn.getAttribute('data-status');
                const statusEl = document.getElementById(statusId);
                
                btn.disabled = true;
                statusEl.textContent = '⏳ Reconnecting...';
                statusEl.style.color = '#FF9800';

                fetch(`/reconnect-adb/\${encodeURIComponent(udid)}`, { method: 'POST' })
                    .then(res => res.json())
                    .then(data => {
                        if (data.success) {
                            statusEl.textContent = '✅ Reconnected! Refreshing stream...';
                            statusEl.style.color = 'green';
                            setTimeout(() => {
                                refreshIframe(iframeId);
                                statusEl.textContent = '';
                            }, 2000);
                        } else {
                            statusEl.textContent = '❌ Gagal: ' + data.error;
                            statusEl.style.color = 'red';
                        }
                    })
                    .catch(err => {
                        statusEl.textContent = '❌ Error: ' + err.message;
                        statusEl.style.color = 'red';
                    })
                    .finally(() => {
                        setTimeout(() => { btn.disabled = false; }, 3000);
                    });
            });
        });
    </script>
</body>
</html>
"""

@app.route('/reconnect-adb/<udid>', methods=['POST'])
def reconnect_adb(udid):
    try:
        ssh = create_ssh_client(ip_address, user_ssh, password_ssh)
        stdin, stdout, stderr = ssh.exec_command(f"adb -s {udid} reconnect")
        out = stdout.read().decode().strip()
        err = stderr.read().decode().strip()
        ssh.close()
        return jsonify({"success": True, "output": out})
    except Exception as e:
        return jsonify({"success": False, "error": str(e)}), 500

@app.route('/devices')
def get_devices():
    get_active_adb_devices(ip_address, user_ssh, password_ssh)
    devices = load_devices_from_json()
    return {"devices": devices}

@app.route('/<target_ip>')
def get_devices_from_dynamic_ip(target_ip):
    excluded = {'devices', 'reconnect-adb', 'favicon.ico'}
    if target_ip in excluded:
        return redirect(url_for('home'))
    try:
        get_active_adb_devices(target_ip, user_ssh, password_ssh)
        return redirect(url_for('home'))
    except Exception as e:
        return {"error": str(e)}, 500

@app.route('/')
def home():
    devices = load_devices_from_json()
    current_host = request.host.split(':')[0]
    all_streaming_links = []
    url_pattern = "http://{}:8000/#!action=stream&udid={}&player=mse&ws=ws%3A%2F%2F{}%3A8000%2F%3Faction%3Dproxy-adb%26remote%3Dtcp%253A8886%26udid%3D{}"

    for device in devices:
        url = url_pattern.format(current_host, device, current_host, device)
        all_streaming_links.append((device, url))

    return render_template_string(html_template, devices_with_urls=all_streaming_links)

if __name__ == '__main__':
    app.run(host='0.0.0.0', port=6969, debug=True)
PYTHON_EOF

    sudo chown "$USERNAME:$USERNAME" "$PYTHON_FILE"
    sudo chmod 644 "$PYTHON_FILE"
    log_success "File main.py berhasil dibuat."
}

#==============================================================================
# Step 4: Generate JSON device list
#==============================================================================

step_generate_device_json() {
    log_info "Step 4: Generating active_devices.json..."

    # Ambil list device, filter yang statusnya 'device' saja
    local devices=$(adb devices | grep -w "device" | awk '{print $1}')
    
    local devices_json='{"active_devices": ['
    local first=true
    
    for serial in $devices; do
        if [[ "$first" == true ]]; then
            devices_json+="\"$serial\""
            first=false
        else
            devices_json+=", \"$serial\""
        fi
    done
    devices_json+=']}'
    
    # Gunakan sudo tee agar tidak kena permission denied saat menulis ke folder monitor
    echo "$devices_json" | python3 -m json.tool | sudo tee "$JSON_FILE" > /dev/null
    
    # Kembalikan kepemilikan ke user
    sudo chown "$USERNAME:$USERNAME" "$JSON_FILE"
    log_success "File $JSON_FILE diperbarui."
}

#==============================================================================
# Step 5: Setup systemd service
#==============================================================================

step_setup_systemd() {
    log_info "Step 5: Checking/Membuat systemd service..."
    
    if [[ -f "$SERVICE_FILE" ]]; then
        log_warn "Service file sudah ada: $SERVICE_FILE"
    else
        # PERBAIKAN: Hapus '>' setelah tee
        cat <<SERVICE_EOF | sudo tee "$SERVICE_FILE" > /dev/null
[Unit]
Description=Monitor Service
After=network.target

[Service]
User=$USERNAME
Group=$USERNAME
WorkingDirectory=$MONITOR_DIR
ExecStart=/usr/bin/python3 $PYTHON_FILE
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
SERVICE_EOF
        log_success "Service file dibuat."
    fi
}

#==============================================================================
# Step 6-8: daemon-reload, enable, restart
#==============================================================================

step_systemctl() {
    log_info "Step 6-8: Running systemctl commands..."
    sudo systemctl daemon-reload
    
    if ! systemctl is-enabled "$SERVICE_NAME" &>/dev/null; then
        sudo systemctl enable "$SERVICE_NAME"
        log_success "Service di-enable."
    fi
    
    sudo systemctl restart "$SERVICE_NAME"
    log_success "Service direstart."
    sudo systemctl status "$SERVICE_NAME" --no-pager -l || true
}

#==============================================================================
# Main
#==============================================================================

main() {
    echo -e "${GREEN}========================================${NC}"
    echo -e "${GREEN}  Setup Phone Monitor Flask Service     ${NC}"
    echo -e "${GREEN}========================================${NC}"
    echo ""
    
    # check_sudo
    step_create_folder
    step_install_deps
    step_create_main_py
    step_generate_device_json
    step_setup_systemd
    step_systemctl
    
    echo ""
    log_success "Setup Phone Monitor selesai! 🎉"
    log_info "Akses dashboard: http://$(grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' <<< "$(hostname -I)") :6969"
}

main "$@"