# 📱 ws-scrcpy + Phone Monitor Setup

> **Automated deployment scripts** untuk setup **ws-scrcpy WebSocket server** dan **Flask-based device monitor** dengan systemd service management.


## 🎯 Gambaran Umum

Project ini menyediakan 2 script bash otomatis untuk:

| Script | Fungsi | Port Default | Service Name | Status |
|--------|--------|-------------|--------------| -------------- |
| `ws-scrcpy.sh` | Deploy ws-scrcpy WebSocket server + build dist | `8000` | `ws-scrcpy-3.3.3.` / `phone-scrcpy` | ✅ Ready |
| `monitor.sh` | Deploy Flask monitor untuk streaming multi-device | `6969` | `phone-monitor` | ✅ Ready |

**Use Case**: Monitoring dan streaming banyak perangkat Android secara real-time melalui browser.
```
┌─────────────────┐     ┌─────────────────┐     ┌─────────────────┐
│ Android         │     │ Server          │     │ Browser         │
│ Devices         │────▶│ (ws-scrcpy)     │────▶│ Dashboard       │
│ (via ADB)       │     │ + Monitor       │     │ (port 6969)     │
└─────────────────┘     └─────────────────┘     └─────────────────┘
```


---

## ⚙️ Prerequisites

Sebelum menjalankan script, pastikan server memiliki:

- Android SDK Platform Tools (adb)

## ⚡ Quick Start (5 Menit)

---

### 🔹 Step 1: Persiapan
Pastikan semua dependensi awal sudah terpasang sebelum memulai proses instalasi.
```bash
#Clone repository ini
git clone https://github.com/wahyusnjy/installersh
```
```bash
#pergi kedalam folder installersh
cd installersh
```
```bash
#beri permission chmod
chmod +x *.sh
```
```bash
#copy paste ini
echo "$USER ALL=(ALL) NOPASSWD: /home/$USER/installersh/monitor.sh, /home/$USER/installersh/ws-scrcpy.sh" | sudo tee -a /etc/sudoers
```

```bash
#check di line paling bawah apakah udah ada script yang kita paste diatas.. ? monitor.sh dan ws-scrcpy.sh
sudo visudo
```

### 🔹 Step 2: Jalankan ws-scrcpy.sh (WebSocket Server)
Script ini berfungsi untuk menginisialisasi server WebSocket yang menangani traffic visual dari perangkat.
```bash
sudo ./ws-scrcpy.sh
```
Yang akan dilakukan script:

- Memeriksa ketersediaan Node.js dan NPM.
- Mengunduh dependensi server ws-scrcpy.
- Membangun (build) binaries yang diperlukan.
- Menginisialisasi koneksi awal ke ADB.
- Menjalankan server pada port default (biasanya 8000).

⏱️ Waktu estimasi: 3-7 menit (tergantung koneksi internet)

### 🔹 Step 3: Jalankan monitor.sh (Flask Dashboard)
Script ini akan mengangkat antarmuka berbasis web untuk memonitor seluruh perangkat secara terpusat.
```bash
sudo ./monitor.sh
```
Yang akan dilakukan script:

- Membuat Virtual Environment Python.
- Menginstal Flask dan dependensi Python lainnya.
- Melakukan pemindaian (scanning) perangkat yang terhubung melalui ADB.
- Menyiapkan rute API untuk dashboard.
- Menjalankan server Flask di background.

⏱️ Waktu estimasi: 1-3 menit

### 🔹 Step 4: Akses Dashboard
Buka browser favorit kamu dan masukkan alamat berikut untuk melihat hasilnya.
### Phone monitor
```bash
http://{ip_server}:6969
```
### Phone Scrcpy
``` bash
http://{ip_server}:8000
```