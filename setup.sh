#!/bin/bash
#
# Comprehensive setup script for the SRS-based SRT Server.
# Run this script with sudo privileges: sudo ./setup.sh
#

set -e

# --- Colors for logging ---
GREEN='\033[0;32m'
NC='\033[0m' # No Color

echo -e "${GREEN}Starting SRS Media Server Setup...${NC}"

# --- Step 1: System Preparation and Dependencies ---
echo -e "${GREEN}Updating system packages and installing dependencies...${NC}"
apt-get update && apt-get upgrade -y
apt-get install -y git build-essential libssl-dev wget apt-transport-https software-properties-common

# --- Step 2: Download and Build SRS ---
echo -e "${GREEN}Downloading and building SRS (Simple Realtime Server)...${NC}"
if [ -d "/opt/srs" ]; then
    echo "SRS directory /opt/srs already exists. Skipping download and build."
else
    cd /opt
    git clone https://github.com/ossrs/srs.git
    cd srs/trunk
    git checkout v6.0.95
    ./configure --srt=on --hls=on --http-api=on --http-server=on --prometheus=on
    make
fi
echo -e "${GREEN}SRS build complete.${NC}"

# --- Step 3: Configure SRS ---
echo -e "${GREEN}Moving SRS configuration files into place...${NC}"
# Note: The srs.conf file should be in the same directory as this script.
# It will be moved to the correct location.
# A check to find the disk name for the user
DISK_NAME=$(lsblk -o NAME,TYPE,MOUNTPOINT | grep 'disk' | awk 'NR==1{print $1}')
echo "Detected primary disk as '${DISK_NAME}'. Updating srs.conf..."
# Create a temporary copy of the srs.conf with the disk name updated.
# Assumes srs.conf is in the same directory as setup.sh
sed "s/disk sda;/disk ${DISK_NAME};/" ./srs.conf > /tmp/srs.conf.tmp
mv /tmp/srs.conf.tmp /opt/srs/trunk/conf/srs.conf

# --- Step 4: Firewall Configuration ---
echo -e "${GREEN}Configuring firewall (ufw)...${NC}"
ufw allow ssh
ufw allow 10080/udp  # SRT Ingest
ufw allow 8080/tcp  # HLS Playback
ufw allow 1985/tcp  # SRS API / UI
ufw allow 9090/tcp  # Prometheus Metrics
ufw allow 3000/tcp  # Grafana
echo "y" | ufw enable || echo "ufw is already active."

# --- Step 5: Run SRS as a Systemd Service ---
echo -e "${GREEN}Setting up systemd service for SRS...${NC}"
# Note: The srs.service file should be in the same directory as this script.
mv ./srs.service /etc/systemd/system/srs.service
systemctl daemon-reload
systemctl enable srs
systemctl start srs

# --- Step 6: Setup Monitoring with Prometheus & Grafana ---
echo -e "${GREEN}Installing and configuring Prometheus...${NC}"
useradd --no-create-home --shell /bin/false prometheus || echo "User prometheus already exists."
mkdir -p /etc/prometheus
mkdir -p /var/lib/prometheus
chown -R prometheus:prometheus /etc/prometheus
chown -R prometheus:prometheus /var/lib/prometheus

# Store current dir
CWD=$(pwd)

cd /tmp/
wget https://github.com/prometheus/prometheus/releases/download/v2.45.0/prometheus-2.45.0.linux-amd64.tar.gz
tar xvfz prometheus-*.tar.gz
cd prometheus-*-amd64
cp prometheus /usr/local/bin/
cp promtool /usr/local/bin/
chown prometheus:prometheus /usr/local/bin/prometheus
chown prometheus:prometheus /usr/local/bin/promtool
cp -r consoles /etc/prometheus
cp -r console_libraries /etc/prometheus
# Move our custom prometheus.yml, assuming it's in the same dir as setup.sh
mv ${CWD}/prometheus.yml /etc/prometheus/prometheus.yml
chown -R prometheus:prometheus /etc/prometheus/

echo -e "${GREEN}Setting up systemd service for Prometheus...${NC}"
# Note: The prometheus.service file should be in the same directory as this script.
mv ${CWD}/prometheus.service /etc/systemd/system/prometheus.service

# Return to original dir
cd ${CWD}

systemctl daemon-reload
systemctl enable prometheus
systemctl start prometheus

echo -e "${GREEN}Installing Grafana...${NC}"
wget -q -O - https://apt.grafana.com/gpg.key | apt-key add -
echo "deb https://apt.grafana.com stable main" | tee /etc/apt/sources.list.d/grafana.list
apt-get update
apt-get install -y grafana
systemctl enable grafana-server
systemctl start grafana-server

echo -e "${GREEN}Setup Complete!${NC}"
echo
echo "--- How to Use ---"
echo "1. Send your SRT stream to: srt://<your_server_ip>:10080?streamid=live/my_stream"
echo "2. Watch the HLS stream at: http://<your_server_ip>:8080/live/my_stream.m3u8"
echo "3. Access the SRS Web UI at: http://<your_server_ip>:1985/console/"
echo "4. Access the Grafana Dashboard at: http://<your_server_ip>:3000 (login: admin/admin)"
echo "   - Add Prometheus as a data source (http://localhost:9090)."
echo "   - Import Grafana dashboard ID: 13414"
echo "--------------------"
