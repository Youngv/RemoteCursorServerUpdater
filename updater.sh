#!/bin/bash

# =========================================================
# Cursor Remote Server Update Script
# Used to download Cursor server files locally and then upload them to a remote Linux server
# Compatible with Windows (Git Bash/WSL), macOS, and Linux
# =========================================================

# ==================== Local Configuration ====================
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )"
LOCAL_DOWNLOAD_DIR="$SCRIPT_DIR/cursor_downloads" # Local download directory

# Remote server configuration
REMOTE_PORT=22 # SSH port
REMOTE_USER="root" # Remote username
REMOTE_HOST="192.168.1.4" # Remote host

# ==================== Proxy Configuration ====================
# Proxy settings for downloading files (optional)
# Leave empty to disable proxy
# Examples:
#   HTTP_PROXY="http://127.0.0.1:7890"
#   HTTP_PROXY="http://user:pass@proxy.company.com:8080"
#   HTTP_PROXY="socks5://127.0.0.1:1080"
HTTP_PROXY="http://127.0.0.1:7890" # HTTP/HTTPS proxy
SOCKS_PROXY="socks5://127.0.0.1:7890" # SOCKS proxy (alternative to HTTP_PROXY)

# ==================== Target Architecture Configuration ====================
# Local architecture - determines which version you want to download locally
# Possible values: "x64" or "arm64"
# - x64: For Intel/AMD processors (most Windows PCs)
# - arm64: For ARM-based processors (ARM Windows PCs)
LOCAL_ARCH="x64"

# Remote architecture - determines which version you want to use on the remote server
# Possible values: "x64" or "arm64"
# - x64: For Intel/AMD servers (most common)
# - arm64: For ARM-based servers (e.g., AWS Graviton)
REMOTE_ARCH="x64"

# Remote operating system - usually Linux
# Possible values: "linux"
# Note: Cursor server currently mainly supports Linux
REMOTE_OS="linux"

# ==================== Script Functions ====================

# Output colored messages
print_message() {
    local color=$1
    local message=$2

    case $color in
        "green") echo -e "\033[0;32m$message\033[0m" ;;
        "red") echo -e "\033[0;31m$message\033[0m" ;;
        "yellow") echo -e "\033[0;33m$message\033[0m" ;;
        "blue") echo -e "\033[0;34m$message\033[0m" ;;
        *) echo "$message" ;;
    esac
}

# Check if a command exists
check_command() {
    if ! command -v $1 &> /dev/null; then
        print_message "red" "Error: Command '$1' not found, please install it first."
        exit 1
    fi
}

# Configure proxy settings for curl
configure_proxy() {
    CURL_PROXY_ARGS=""
    
    # Check for environment variables first
    if [[ -n "$https_proxy" || -n "$HTTPS_PROXY" ]]; then
        local env_proxy="${https_proxy:-$HTTPS_PROXY}"
        print_message "yellow" "Using HTTPS proxy from environment: $env_proxy"
        CURL_PROXY_ARGS="--proxy $env_proxy"
    elif [[ -n "$http_proxy" || -n "$HTTP_PROXY_ENV" ]]; then
        local env_proxy="${http_proxy:-$HTTP_PROXY_ENV}"
        print_message "yellow" "Using HTTP proxy from environment: $env_proxy"
        CURL_PROXY_ARGS="--proxy $env_proxy"
    # Then check script configuration
    elif [[ -n "$HTTP_PROXY" ]]; then
        print_message "yellow" "Using configured HTTP proxy: $HTTP_PROXY"
        CURL_PROXY_ARGS="--proxy $HTTP_PROXY"
    elif [[ -n "$SOCKS_PROXY" ]]; then
        print_message "yellow" "Using configured SOCKS proxy: $SOCKS_PROXY"
        CURL_PROXY_ARGS="--proxy $SOCKS_PROXY"
    else
        print_message "blue" "No proxy configured, using direct connection"
    fi
}

# Get Cursor version information
get_cursor_version() {
    if ! command -v cursor &> /dev/null; then
        print_message "red" "Error: 'cursor' command not found. Please ensure Cursor is installed."
        exit 1
    fi

    print_message "blue" "Fetching Cursor version information..."

    # Run cursor --version and capture the output
    local version_info=$(cursor --version)

    # Use regex to extract version, commit hash, and architecture
    CURSOR_VERSION=$(echo "$version_info" | sed -n '1p')
    CURSOR_COMMIT=$(echo "$version_info" | sed -n '2p')
    CURSOR_ARCH=$(echo "$version_info" | sed -n '3p')

    print_message "green" "Retrieved Cursor information:"
    print_message "green" "  Version: $CURSOR_VERSION"
    print_message "green" "  Commit: $CURSOR_COMMIT"
    print_message "green" "  Architecture: $CURSOR_ARCH"
}

# Download Cursor server
download_cursor_server() {
    print_message "blue" "Preparing to download Cursor server..."

    # Configure proxy settings
    configure_proxy

    # Create download directory
    mkdir -p "$LOCAL_DOWNLOAD_DIR"

    # Build download URL
    DOWNLOAD_URL="https://cursor.blob.core.windows.net/remote-releases/${CURSOR_VERSION}-${CURSOR_COMMIT}/vscode-reh-${REMOTE_OS}-${REMOTE_ARCH}.tar.gz"

    # Set download filename
    DOWNLOAD_FILENAME="cursor-server-${CURSOR_VERSION}-${CURSOR_COMMIT}-${REMOTE_OS}-${REMOTE_ARCH}.tar.gz"
    DOWNLOAD_PATH="$LOCAL_DOWNLOAD_DIR/$DOWNLOAD_FILENAME"

    print_message "yellow" "Download URL: $DOWNLOAD_URL"
    print_message "yellow" "Downloading to: $DOWNLOAD_PATH"

    # Build curl command with proxy if configured
    CURL_CMD="curl -L --connect-timeout 30 --max-time 300"
    if [[ -n "$CURL_PROXY_ARGS" ]]; then
        CURL_CMD="$CURL_CMD $CURL_PROXY_ARGS"
    fi
    CURL_CMD="$CURL_CMD \"$DOWNLOAD_URL\" -o \"$DOWNLOAD_PATH\""

    print_message "blue" "Executing: $CURL_CMD"

    # Download the file
    if eval $CURL_CMD; then
        print_message "green" "Cursor server downloaded successfully!"
    else
        print_message "red" "Download failed!"
        print_message "red" "Please check your network connection and proxy settings."
        exit 1
    fi
}

# Upload and deploy Cursor server to remote host
deploy_to_remote() {
    print_message "blue" "Preparing to upload to remote server..."

    # Build SSH command prefix
    SSH_CMD="ssh -p $REMOTE_PORT ${REMOTE_USER}@${REMOTE_HOST}"
    SCP_CMD="scp -P $REMOTE_PORT"

    # Ensure remote directory exists
    print_message "yellow" "Creating remote directory structure..."
    $SSH_CMD "mkdir -p ~/.cursor-server/cli/servers/Stable-${CURSOR_COMMIT}/server/"

    # Upload the file
    print_message "yellow" "Uploading server files to remote host..."
    $SCP_CMD "$DOWNLOAD_PATH" "${REMOTE_USER}@${REMOTE_HOST}:~/.cursor-server/cursor-server.tar.gz"

    if [ $? -ne 0 ]; then
        print_message "red" "Upload failed!"
        exit 1
    fi

    # Extract the file
    print_message "yellow" "Extracting files on remote host..."
    $SSH_CMD "tar -xzf ~/.cursor-server/cursor-server.tar.gz -C ~/.cursor-server/cli/servers/Stable-${CURSOR_COMMIT}/server/ --strip-components=1"

    if [ $? -ne 0 ]; then
        print_message "red" "Extraction failed!"
        exit 1
    fi

    # Clean up temporary files
    print_message "yellow" "Cleaning up remote temporary files..."
    $SSH_CMD "rm ~/.cursor-server/cursor-server.tar.gz"

    print_message "green" "Deployment complete! Server files have been successfully installed on the remote host."
    print_message "green" "Remote server path: ~/.cursor-server/cli/servers/Stable-${CURSOR_COMMIT}/server/"
}

# ==================== Main Program ====================

# Check operating system and provide guidance
if [[ "$OSTYPE" == "msys" || "$OSTYPE" == "win32" ]]; then
    print_message "yellow" "Detected Windows environment. Ensure you have:"
    print_message "yellow" "  - Git Bash or WSL installed"
    print_message "yellow" "  - SSH client available"
    print_message "yellow" "  - curl command available"
fi

# Check necessary commands
check_command "curl"
check_command "ssh"
check_command "scp"

# Get Cursor version information
get_cursor_version

# Download Cursor server
download_cursor_server

# Confirm upload
print_message "blue" "Preparing to upload to remote server ${REMOTE_USER}@${REMOTE_HOST}:${REMOTE_PORT}"
print_message "yellow" "Continue? [y/N]: "
read -r confirmation

if [[ $confirmation =~ ^[Yy]$ ]]; then
    deploy_to_remote
else
    print_message "yellow" "Upload canceled. Files have been downloaded locally: $DOWNLOAD_PATH"
fi

print_message "green" "Script execution complete!"
