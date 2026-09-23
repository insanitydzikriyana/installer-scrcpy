#!/bin/bash

# Exit on error
set -e

echo "Starting registautomation installation..."

# 1. Dapatkan nama user saat ini dan direktori home
CURRENT_USER=$(whoami)
HOME_DIR=$HOME

echo "Running as user: $CURRENT_USER"
echo "Home directory: $HOME_DIR"

# 2. Clone repository
TARGET_DIR="$HOME_DIR/registautomation"
if [ -d "$TARGET_DIR" ]; then
    echo "Directory $TARGET_DIR already exists. Pulling latest changes..."
    cd "$TARGET_DIR"
    git pull
else
    echo "Cloning repository to $TARGET_DIR..."
    git clone https://github.com/wahyusnjy/registautomation.git "$TARGET_DIR"
fi

# 3. Setup virtual environment and install dependencies
echo "Setting up virtual environment in $TARGET_DIR/backend..."
cd "$TARGET_DIR/backend"

if [ ! -d ".venv" ]; then
    python3 -m venv .venv
fi

source .venv/bin/activate
if [ -f "requirements.txt" ]; then
    echo "Installing requirements..."
    pip install -r requirements.txt
else
    echo "No requirements.txt found, skipping pip install."
fi
deactivate

# 4. Generate systemd service file dynamically
SERVICE_FILE="/tmp/registautomation.service"
echo "Generating systemd service file at $SERVICE_FILE..."

cat <<EOF > "$SERVICE_FILE"
[Unit]
Description=Grazing Device Farm Orchestrator (FastAPI)
After=network.target

[Service]
# Automatically generated
User=$CURRENT_USER
Group=$CURRENT_USER
WorkingDirectory=$TARGET_DIR/backend
ExecStart=$TARGET_DIR/backend/.venv/bin/python run.py

# Auto-restart jika aplikasi crash
Restart=always
RestartSec=5

# Supaya log python langsung masuk ke journalctl tanpa delay
Environment=PYTHONUNBUFFERED=1  

[Install]
WantedBy=multi-user.target
EOF

echo "Systemd service file created successfully."
echo "Content of $SERVICE_FILE:"
cat "$SERVICE_FILE"

# 5. Move to /etc/systemd/system/ and enable service
echo "Requesting sudo privileges to move service file and configure systemctl..."

sudo cp "$SERVICE_FILE" /etc/systemd/system/registautomation.service
sudo systemctl daemon-reload
sudo systemctl enable registautomation
sudo systemctl start registautomation

echo "Installation and setup complete!"
echo "You can check the service status with: sudo systemctl status registautomation"
