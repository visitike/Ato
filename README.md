# Production-Ready SRT Server with SRS

This repository contains the configuration files and an automated setup script to deploy a production-ready SRT (Secure Reliable Transport) server on a fresh **Ubuntu 22.04 LTS (64-bit)** instance.

The server is built using **SRS (Simple Realtime Server)**, a high-performance, open-source media server that provides a complete solution for SRT ingest, HLS/UDP output, and real-time monitoring.

## Features

- **Multi-Feed Ingest:** Ingest up to 20+ simultaneous SRT feeds on a single port (`10080/udp`).
- **Automatic HLS Output:** Each incoming SRT stream is automatically packaged as an HLS stream, available for playback on web and mobile devices via a built-in HTTP server (`port 8080`).
- **Automatic UDP Output:** Each stream is also forwarded to a multicast UDP address for internal distribution.
- **Web Management UI:** A built-in web dashboard from SRS to monitor server status, view active streams, and see connected clients (`port 1985`).
- **Real-time Monitoring Dashboard:** A pre-configured Prometheus and Grafana stack to visualize server metrics, including connections, bandwidth, and latency (`port 3000`).
- **Automated Setup:** A single script to install and configure all components.
- **Secure:** Includes basic firewall configuration to expose only necessary ports.

---

## Getting Started

To set up your SRT server, you will need a fresh Ubuntu 22.04 LTS server instance.

### 1. Clone the Repository

First, clone this repository to your home directory on the server.

```bash
git clone <repository_url>
cd <repository_directory>
```

This will give you the following files:
- `setup.sh`: The automated installation script.
- `srs.conf`: The SRS configuration file.
- `srs.service`: The systemd service file for SRS.
- `prometheus.yml`: The configuration for Prometheus.
- `prometheus.service`: The systemd service file for Prometheus.
- `README.md`: This instruction file.

### 2. Run the Setup Script

Execute the `setup.sh` script with `sudo` privileges. This script will handle everything: installing dependencies, compiling SRS, configuring the services, and starting them.

```bash
sudo chmod +x setup.sh
sudo ./setup.sh
```
The script will take several minutes to complete, as it needs to compile SRS from the source. It will print its progress at each step.

### 3. Post-Installation: Configure Grafana

After the script finishes, your server will be running, but you need to perform one manual step to get the monitoring dashboard working.

1.  **Access Grafana:** Open your web browser and navigate to `http://<your_server_ip>:3000`.
2.  **Login:** Use the default credentials:
    -   **Username:** `admin`
    -   **Password:** `admin`
    (You will be prompted to set a new password).
3.  **Add Data Source:**
    -   On the left menu, click the gear icon and go to **Data Sources**.
    -   Click **Add data source** and select **Prometheus**.
    -   Set the **URL** to `http://localhost:9090`.
    -   Click **Save & Test**. You should see a "Data source is working" message.
4.  **Import Dashboard:**
    -   On the left menu, click the plus icon and select **Import**.
    -   In the **Import via grafana.com** text box, enter the dashboard ID: `13414`.
    -   Click **Load**.
    -   On the next screen, select your Prometheus data source from the dropdown menu.
    -   Click **Import**.

You will now have a complete, real-time dashboard for your SRT server.

---

## How to Use Your SRT Server

Your server is now ready to receive streams.

### Publishing a Stream

You can use any SRT-compatible software (like OBS) or hardware encoder to send a stream to the server. The stream URL uses the `streamid` parameter to define the path for the HLS and UDP outputs.

- **SRT Server URL:** `srt://<your_server_ip>:10080`
- **StreamID Format:** `?streamid=app_name/stream_name`

**Example using FFmpeg:**
To send a test signal named `test_stream` under the `live` application:

```bash
ffmpeg -re -f lavfi -i testsrc=size=1920x1080:rate=30 \
-c:v libx264 -preset veryfast -b:v 3000k -maxrate 3000k -bufsize 6000k \
-c:a aac -b:a 128k \
-f srt "srt://<your_server_ip>:10080?streamid=live/test_stream"
```

### Accessing Outputs

- **HLS Playback URL:** `http://<your_server_ip>:8080/live/test_stream.m3u8`
- **UDP Output Address:** `udp://@239.0.0.1:20000` (This is the default for non-numeric stream names).

### Management and Monitoring

- **SRS Web UI:** `http://<your_server_ip>:1985/console/`
- **Grafana Dashboard:** `http://<your_server_ip>:3000`

---

## A Note on Bitrate Control

The original request mentioned per-client bitrate control from the dashboard. This setup provides the following:

- **Client-Side Adaptive Bitrate:** The SRT protocol natively supports adaptive bitrate, allowing the *client* to adjust its bitrate based on network conditions to maintain a stable stream.
- **Monitoring:** You can view the real-time bitrate of each stream in both the SRS Web UI and the Grafana dashboard.
- **Manual Control:** While you cannot *adjust* the bitrate from the dashboard, you can **kick/disconnect** a problematic stream from the **SRS Web UI**. This allows you to force a client to reconnect, which can sometimes resolve issues.

Direct server-side bitrate manipulation for SRT is a highly complex feature not commonly available in standard open-source media servers. The provided solution offers a robust combination of monitoring and basic control suitable for most production environments.
