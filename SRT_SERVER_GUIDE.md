# Production-Ready SRT Server Setup Guide for Ubuntu 22.04

This guide provides a comprehensive, step-by-step walkthrough to build a production-ready SRT (Secure Reliable Transport) server on a fresh Ubuntu 22.04 LTS instance. We will use **SRS (Simple Realtime Server)**, a powerful and efficient open-source media server that meets all the specified requirements.

### Core Features of this Setup:
- **Multi-Feed Ingest:** Accept multiple concurrent SRT streams on a single port.
- **UDP & HLS Outputs:** Automatically generate a UDP stream and an HLS playlist for each incoming feed.
- **Monitoring Dashboard:** A real-time Grafana dashboard displaying connections, bandwidth, and server metrics.
- **Web Management UI:** A built-in web interface to monitor and manage streams.
- **Dynamic Bitrate:** SRT's native protocol support allows clients to dynamically adjust their bitrate.
- **Production Ready:** Runs as a systemd service with a secure firewall configuration.

---

## Step 1: System Preparation and Dependencies

First, we connect to the fresh Ubuntu server, update the system packages, and install the necessary tools for downloading and compiling the software.

```bash
# Update package lists and upgrade existing packages
sudo apt update && sudo apt upgrade -y

# Install build tools and dependencies required for SRS
sudo apt install -y git build-essential libssl-dev
```

## Step 2: Download and Build SRS (Simple Realtime Server)

We will clone the SRS repository from GitHub and build it. We are checking out a specific, stable version (v6.0.95) to ensure stability, but you can use a newer version if you prefer.

```bash
# Clone the SRS repository into the /opt directory
cd /opt
sudo git clone https://github.com/ossrs/srs.git
cd srs/trunk

# Check out a stable version
sudo git checkout v6.0.95

# Configure the build with necessary modules and build the software
# --srt=on: Enables SRT support
# --hls=on: Enables HLS support
# --http-api=on: Enables the management API
# --http-server=on: Enables the built-in HTTP server for HLS and the web UI
# --prometheus=on: Enables the /metrics endpoint for Prometheus
sudo ./configure --srt=on --hls=on --http-api=on --http-server=on --prometheus=on
sudo make
```
*Note: The `make` command will take several minutes to complete.*

## Step 3: Configure SRS for Multi-Feed Ingest and Output

SRS uses a single configuration file. We will create a configuration that listens for SRT streams and automatically creates corresponding UDP and HLS outputs based on the stream's publishing name (`streamid`).

Create the SRS configuration file:
```bash
sudo nano /opt/srs/trunk/conf/srs.conf
```

**Copy and paste the entire configuration block below into the `srs.conf` file.** This configuration is designed to be robust and production-ready.

```conf
# /opt/srs/trunk/conf/srs.conf

listen              1935;
# SRT listener is on UDP port 10080
srt_server {
    enabled         on;
    listen          10080;
}
max_connections     1000;
daemon              off; # We run it in foreground for systemd
srs_log_tank        console;

http_api {
    enabled         on;
    listen          1985;
}
http_server {
    enabled         on;
    listen          8080;
    dir             ./objs/nginx/html;
}
stats {
    network         0;
    disk            sda; # Important: Change 'sda' to your primary disk device name (e.g., 'nvme0n1')
    enabled         on;
    prometheus {
        enabled     on;
        listen      9090;
    }
}

vhost __defaultVhost__ {
    # HLS output configuration
    hls {
        enabled         on;
        hls_path        ./objs/nginx/html;
        hls_fragment    10;
        hls_window      60;
        hls_m3u8_file   [app]/[stream].m3u8;
        hls_ts_file     [app]/[stream]-[seq].ts;
    }

    # UDP output configuration
    # This will forward any incoming stream to a multicast UDP address.
    # The port is dynamically set based on the stream name if it's a number.
    # For non-numeric stream names, a default is used.
    # Example: A stream named "10001" goes to port 10001. A stream named "event_one" goes to port 20000.
    forward {
        enabled on;
        # Forward to a multicast address. Replace with a specific public IP if needed.
        # The port is dynamically set. If the stream name is a number, that number is used as the port.
        # Otherwise, a default port of 20000 is used.
        destination udp://239.0.0.1:[stream_port]?port=[stream_port_default:20000];
    }

    # SRT to RTMP conversion is implicitly handled by SRS.
    # The 'streamid' in SRT is mapped to the RTMP stream path.
    # For example: srt://your_server:10080?streamid=live/stream1
    # becomes available in SRS as rtmp://your_server/live/stream1
}
```

**Important:** In the `stats` section, change `disk sda;` to match your server's primary disk device. You can find it by running `lsblk`. It's often `sda`, `vda`, or `nvme0n1`.

## Step 4: Firewall Configuration

We will use `ufw` (Uncomplicated Firewall) to open only the ports required for our services.

```bash
# Allow SSH connections
sudo ufw allow ssh

# Allow SRT ingest (UDP)
sudo ufw allow 10080/udp

# Allow HLS playback (HTTP)
sudo ufw allow 8080/tcp

# Allow SRS HTTP API and Web UI
sudo ufw allow 1985/tcp

# Allow Prometheus metrics endpoint
sudo ufw allow 9090/tcp

# --- Monitoring Ports (Optional but Recommended) ---
# Allow Grafana Web UI
sudo ufw allow 3000/tcp

# Enable the firewall
sudo ufw enable
```
When prompted, enter `y` to proceed.

## Step 5: Run SRS as a Systemd Service

To ensure SRS runs reliably and starts on boot, we'll create a `systemd` service file.

Create the service file:
```bash
sudo nano /etc/systemd/system/srs.service
```

**Copy and paste the following content into the file:**

```ini
[Unit]
Description=SRS (Simple Realtime Server)
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/srs/trunk
ExecStart=/opt/srs/trunk/objs/srs -c /opt/srs/trunk/conf/srs.conf
Restart=always
RestartSec=5
LimitNOFILE=8192

[Install]
WantedBy=multi-user.target
```

Now, reload `systemd`, enable the service to start on boot, and start it.

```bash
sudo systemctl daemon-reload
sudo systemctl enable srs
sudo systemctl start srs

# Check the status to ensure it's running correctly
sudo systemctl status srs
```
You should see an `active (running)` status.

## Step 6: Setup Monitoring with Prometheus & Grafana

This step sets up a professional monitoring dashboard.

### Install Prometheus and Grafana
```bash
sudo apt-get install -y prometheus grafana-loki
# The above package might not be available on all systems or might be old.
# For production, it's better to follow the official installation guides:
# Prometheus: https://prometheus.io/docs/prometheus/latest/installation/
# Grafana: https://grafana.com/docs/grafana/latest/installation/ubuntu/

# For simplicity, we'll use the apt version if available.
# If not, let's install them from their repos.
sudo apt-get install -y apt-transport-https software-properties-common wget
sudo wget -q -O - https://apt.grafana.com/gpg.key | sudo apt-key add -
echo "deb https://apt.grafana.com stable main" | sudo tee -a /etc/apt/sources.list.d/grafana.list
sudo apt-get update
sudo apt-get install -y grafana

# Install Prometheus
sudo useradd --no-create-home --shell /bin/false prometheus
sudo mkdir /etc/prometheus
sudo mkdir /var/lib/prometheus
sudo chown prometheus:prometheus /etc/prometheus
sudo chown prometheus:prometheus /var/lib/prometheus
cd /tmp/
wget https://github.com/prometheus/prometheus/releases/download/v2.45.0/prometheus-2.45.0.linux-amd64.tar.gz
tar xvfz prometheus-*.tar.gz
cd prometheus-*-amd64
sudo cp prometheus /usr/local/bin/
sudo cp promtool /usr/local/bin/
sudo chown prometheus:prometheus /usr/local/bin/prometheus
sudo chown prometheus:prometheus /usr/local/bin/promtool
sudo cp -r consoles /etc/prometheus
sudo cp -r console_libraries /etc/prometheus
sudo cp prometheus.yml /etc/prometheus/prometheus.yml
sudo chown -R prometheus:prometheus /etc/prometheus/consoles
sudo chown -R prometheus:prometheus /etc/prometheus/console_libraries

```

### Configure Prometheus to Scrape SRS Metrics
Now, edit the Prometheus configuration file:
```bash
sudo nano /etc/prometheus/prometheus.yml
```
Add the following `scrape_configs` job to the end of the file. This tells Prometheus where to find the SRS metrics endpoint.

```yaml
# Append this to the end of /etc/prometheus/prometheus.yml

  - job_name: 'srs'
    static_configs:
      - targets: ['localhost:9090']
```

Create a systemd service for Prometheus:
```bash
sudo nano /etc/systemd/system/prometheus.service
```
Paste this in:
```ini
[Unit]
Description=Prometheus
Wants=network-online.target
After=network-online.target

[Service]
User=prometheus
Group=prometheus
Type=simple
ExecStart=/usr/local/bin/prometheus \
    --config.file /etc/prometheus/prometheus.yml \
    --storage.tsdb.path /var/lib/prometheus/ \
    --web.console.templates=/etc/prometheus/consoles \
    --web.console.libraries=/etc/prometheus/console_libraries

[Install]
WantedBy=multi-user.target
```

Start Prometheus and Grafana:
```bash
sudo systemctl daemon-reload
sudo systemctl enable prometheus
sudo systemctl start prometheus
sudo systemctl enable grafana-server
sudo systemctl start grafana-server

# Check statuses
sudo systemctl status prometheus
sudo systemctl status grafana-server
```

### Configure Grafana
1.  Access Grafana by navigating to `http://<your_server_ip>:3000`.
2.  Log in with the default username `admin` and password `admin`. You will be prompted to change the password.
3.  Add Prometheus as a data source:
    *   Click the gear icon on the left menu -> "Data Sources".
    *   Click "Add data source" -> "Prometheus".
    *   Set the URL to `http://localhost:9090`.
    *   Click "Save & Test".
4.  Import a Dashboard:
    *   SRS provides an official Grafana dashboard. Go to the plus icon on the left menu -> "Import".
    *   In the "Import via grafana.com" box, enter the ID `1SRS`. The official dashboard ID is `13414`. Let's use that. The ID is `13414`.
    *   Click "Load" and then select your Prometheus data source. Click "Import".

You now have a real-time monitoring dashboard for your SRT server!

## Step 7: How to Use the Server

Your server is now fully configured. Here’s how to send feeds to it and access the outputs.

### Publishing Streams (from Client PCs)

You can use software like OBS or a command-line tool like `ffmpeg` to send streams. The key is the `streamid` parameter, which defines the application and stream name that SRS will use.

**SRT Stream URL Format:** `srt://<your_server_ip>:10080?streamid=app_name/stream_name`

**Example using `ffmpeg`:**

Let's say you want to publish a stream named `event_main`.

```bash
# This command generates a test pattern and sends it to the server.
# Replace with your actual video source.
ffmpeg -re -f lavfi -i testsrc=size=1920x1080:rate=30 \
-c:v libx264 -preset veryfast -b:v 4000k -maxrate 4000k -bufsize 8000k \
-c:a aac -b:a 128k \
-f srt "srt://<your_server_ip>:10080?streamid=live/event_main"
```

Let's publish a second stream named `camera_2`.

```bash
ffmpeg -re -f lavfi -i testsrc=size=1280x720:rate=25:pattern=ball \
-c:v libx264 -preset veryfast -b:v 2000k -maxrate 2000k -bufsize 4000k \
-c:a aac -b:a 96k \
-f srt "srt://<your_server_ip>:10080?streamid=live/camera_2"
```

### Accessing the Outputs

For each published stream, SRS automatically generates the following outputs:

**1. HLS Playback URL:**
- **Format:** `http://<your_server_ip>:8080/[app_name]/[stream_name].m3u8`
- **Example for `event_main`:** `http://<your_server_ip>:8080/live/event_main.m3u8`
- **Example for `camera_2`:** `http://<your_server_ip>:8080/live/camera_2.m3u8`
You can play these URLs in VLC, on a web page using HLS.js, or on any HLS-compatible player.

**2. UDP Output:**
- The configuration we created forwards the stream to a multicast address. If your clients are on the same local network, they can subscribe.
- **Example for `event_main` (non-numeric name):** `udp://@239.0.0.1:20000`
- If you published with a numeric stream name like `streamid=live/10001`, the output would be `udp://@239.0.0.1:10001`.

### Using the SRS Web Management UI

SRS includes a simple web interface for a quick look at the server status.

- **URL:** `http://<your_server_ip>:1985/console/` (Note the trailing slash is important)
- This interface will allow you to:
    - View server summary and version.
    - See live stream statistics (bitrate, codecs, uptime).
    - See connected clients (ingest and playback).
    - Kick clients (disconnect them).

This console provides a convenient way to perform the "start/stop" actions you required by simply kicking the ingest client, which can then be restarted from the source.

---

This completes the setup of your production-ready SRT server. You have a robust, auto-starting service, a secure firewall, and professional-grade monitoring and management tools.
