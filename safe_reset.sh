#!/bin/bash
#
# Safe System Reset Script
#
# This script is designed to reset a Debian-based system to a cleaner state.
# It keeps user home directories intact while removing extra packages,
# resetting system configurations, and cleaning up various parts of the system.
#
# WARNING: This script is powerful and can cause significant changes to your
# system. Run it with caution and at your own risk. It is highly recommended
# to back up important data before proceeding.
#
# USAGE: sudo ./safe_reset.sh

set -e

# --- Root Check ---
if [ "$(id -u)" -ne 0 ]; then
  echo "This script must be run as root. Please use 'sudo ./safe_reset.sh'" >&2
  exit 1
fi

# --- Configuration ---

# Core packages to ensure are installed.
CORE_PACKAGES=(
    "ubuntu-minimal"
    "build-essential"
    "linux-generic"
    "ufw"
    "openssh-server"
)

# Unwanted packages to remove.
UNWANTED_PACKAGES=(
    "apache2*"
    "nginx*"
    "samba*"
    "docker*"
    "gnome-games"
    "libreoffice*"
    "thunderbird"
    "rhythmbox"
)

# --- Functions ---

# Function to ask for user confirmation
confirm() {
    # call with a prompt string or use a default
    read -r -p "${1:-Are you sure?} [y/N] " response
    case "$response" in
        [yY][eE][sS]|[yY])
            true
            ;;
        *)
            false
            ;;
    esac
}

# 1. Update system and reinstall core packages
update_and_reinstall() {
    echo "### 1. Updating system and reinstalling core packages ###"
    apt-get update
    apt-get -y upgrade
    apt-get -y dist-upgrade
    apt-get -y install --reinstall "${CORE_PACKAGES[@]}"
    echo "### Done. ###"
    echo
}

# 2. Remove unwanted packages
remove_unwanted() {
    echo "### 2. Removing unwanted packages ###"
    echo "The following packages will be considered for removal:"
    echo "${UNWANTED_PACKAGES[@]}"
    if confirm "Do you want to remove these unwanted packages?"; then
        apt-get -y purge "${UNWANTED_PACKAGES[@]}"
        echo "### Done. ###"
    else
        echo "Skipping package removal."
    fi
    echo
}

# 3. Auto remove unused dependencies
autoremove_dependencies() {
    echo "### 3. Autoremoving unused dependencies ###"
    if confirm "Do you want to autoremove unused dependencies?"; then
        apt-get -y autoremove
        echo "### Done. ###"
    else
        echo "Skipping autoremove."
    fi
    echo
}

# 4. Reset /etc configuration files
reset_etc_configs() {
    echo "### 4. Resetting /etc configuration files ###"
    echo "WARNING: This is a dangerous operation. It will attempt to revert"
    echo "configuration files in /etc to their package defaults."
    echo "A backup of your current /etc directory will be created in /var/backups."

    if ! confirm "Do you want to proceed with resetting /etc configurations?"; then
        echo "Skipping /etc reset."
        return
    fi

    # Create a backup
    BACKUP_FILE="/var/backups/etc-backup-$(date +%Y%m%d%H%M%S).tar.gz"
    echo "Creating backup of /etc to ${BACKUP_FILE}..."
    tar -czf "${BACKUP_FILE}" /etc
    echo "Backup complete."

    # Ensure debsums is installed
    if ! dpkg -s debsums &> /dev/null; then
        echo "Installing debsums to check for modified config files..."
        apt-get -y install debsums
    fi

    echo "Checking for modified configuration files... (this may take a while)"
    # debsums returns non-zero if it finds changed files, so `|| true` prevents script exit
    MODIFIED_FILES_OUTPUT=$(debsums --config --changed 2>/dev/null || true)

    if [ -z "$MODIFIED_FILES_OUTPUT" ]; then
        echo "No modified configuration files found."
    else
        echo "The following modified configuration files were found:"
        echo "$MODIFIED_FILES_OUTPUT"
        if confirm "Do you want to attempt to restore these files to their defaults by reinstalling packages?"; then
            # Extract file paths from the output
            MODIFIED_FILES=$(echo "$MODIFIED_FILES_OUTPUT" | cut -d' ' -f4)

            # Find the packages that own these files.
            PACKAGES_TO_REINSTALL=$(dpkg-query -S $MODIFIED_FILES | cut -d: -f1 | sort -u | tr '\n' ' ')

            if [ -n "$PACKAGES_TO_REINSTALL" ]; then
                echo "Reinstalling the following packages to restore configs:"
                echo "$PACKAGES_TO_REINSTALL"
                apt-get -y -o Dpkg::Options::="--force-confnew" install --reinstall $PACKAGES_TO_REINSTALL
            else
                echo "Could not determine packages for the modified files."
            fi
        fi
    fi

    echo "### Done. ###"
    echo
}

# 5. Remove old custom services
remove_custom_services() {
    echo "### 5. Removing custom systemd services ###"
    CUSTOM_SERVICES_PATH="/etc/systemd/system"
    if [ ! -d "$CUSTOM_SERVICES_PATH" ]; then
        echo "Directory $CUSTOM_SERVICES_PATH not found. Skipping."
        return
    fi

    # Find files that are not symlinks.
    CUSTOM_SERVICES=$(find "$CUSTOM_SERVICES_PATH" -maxdepth 1 -type f -name "*.service" -printf "%f\n")

    if [ -z "$CUSTOM_SERVICES" ]; then
        echo "No custom systemd services found in $CUSTOM_SERVICES_PATH."
    else
        echo "The following potential custom services were found:"
        echo "$CUSTOM_SERVICES"
        if confirm "Do you want to disable and remove these services?"; then
            for service in $CUSTOM_SERVICES; do
                echo "Disabling and stopping $service..."
                systemctl stop "$service" >/dev/null 2>&1 || true
                systemctl disable "$service" >/dev/null 2>&1 || true
                echo "Removing $CUSTOM_SERVICES_PATH/$service"
                rm "$CUSTOM_SERVICES_PATH/$service"
            done
            echo "Reloading systemd daemon..."
            systemctl daemon-reload
        fi
    fi
    echo "### Done. ###"
    echo
}

# 6. Reset UFW firewall
reset_firewall() {
    echo "### 6. Resetting UFW firewall ###"
    if confirm "This will reset the firewall to its default state, disabling it and deleting all rules. Are you sure?"; then
        ufw --force reset
        ufw default deny incoming
        ufw default allow outgoing
        if dpkg -s openssh-server &> /dev/null; then
            ufw allow ssh
            echo "SSH port allowed in UFW."
        fi
        ufw --force enable
        echo "Firewall has been reset and re-enabled with defaults."
    else
        echo "Skipping firewall reset."
    fi
    echo "### Done. ###"
    echo
}

# 7. Clean temporary directories
clean_temp() {
    echo "### 7. Cleaning temporary directories ###"
    if confirm "Do you want to clean /tmp and /var/tmp? (safe)"; then
        # Use find to safely delete contents.
        find /tmp -mindepth 1 -delete
        find /var/tmp -mindepth 1 -delete
        echo "Temporary directories cleaned."
    else
        echo "Skipping temp directory cleanup."
    fi
    echo "### Done. ###"
    echo
}

# 8. Check disk usage and logs
check_system_status() {
    echo "### 8. Checking system status ###"
    echo "--- Disk Usage ---"
    df -h
    echo
    echo "--- Journald Log Size ---"
    journalctl --disk-usage
    echo
    echo "### Done. ###"
    echo
}

# --- Main Script ---

main() {
    echo "================================================="
    echo "             SAFE SYSTEM RESET"
    echo "================================================="
    echo "This script will perform the following actions:"
    echo "1. Update system and reinstall core packages."
    echo "2. Remove a list of common extra packages."
    echo "3. Autoremove unused dependencies."
    echo "4. (Optional) Reset system configurations in /etc."
    echo "5. (Optional) Remove custom systemd services."
    echo "6. Reset the UFW firewall to defaults."
    echo "7. (Optional) Clean temporary directories."
    echo "8. Display final disk usage and log status."
    echo "9. Reboot the system."
    echo
    echo "Your personal files in /home will NOT be touched."
    echo "================================================="
    echo

    if ! confirm "WARNING: This script will make significant changes to your system. Do you want to proceed?"; then
        echo "Aborting."
        exit 1
    fi

    update_and_reinstall
    remove_unwanted
    autoremove_dependencies
    reset_etc_configs
    remove_custom_services
    reset_firewall
    clean_temp
    check_system_status

    echo "### SYSTEM RESET COMPLETE ###"
    echo "A reboot is required to finalize the process."
    if confirm "Reboot now?"; then
        echo "Rebooting..."
        # reboot
        echo "The 'reboot' command is commented out for safety."
        echo "Uncomment it in the script if you want to enable it."
    else
        echo "Please reboot manually to apply all changes."
    fi
}

main "$@"
