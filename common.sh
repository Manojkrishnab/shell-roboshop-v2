#!/bin/bash

# ─────────────────────────────────────────────────────────────────────────────
# common.sh — Shared utilities for all RoboShop component install scripts.
# Every component script sources this file to get logging, validation,
# language-runtime setup, and systemd service management in one place.
# ─────────────────────────────────────────────────────────────────────────────

# Current user's UID — used to enforce root access before any install begins.
user_id=$(id -u)

# Directory where all RoboShop log files are stored.
logs_folder="/var/log/roboshop"

# Log file for the calling script (e.g. /var/log/roboshop/./cart.sh.log).
logs_file="${logs_folder}/${0}.log"

# Absolute path to the directory that contains the calling script.
# Used later to locate companion .service files shipped alongside each script.
scripts_dir=$(dirname "$(realpath "$0")")

domain_name="manojops.store"

# ANSI color codes for terminal output.
R=$'\e[31m'   # Red   — failure
G=$'\e[32m'   # Green — success
Y=$'\e[33m'   # Yellow — skipped / warning
N=$'\e[0m'    # Reset to default color

# ─────────────────────────────────────────────────────────────────────────────
# check_root — Abort if the script is not running as root (UID 0).
# All install operations require root; call this at the top of every component
# script before doing any real work.
# ─────────────────────────────────────────────────────────────────────────────
check_root(){
    if [ $user_id -ne 0 ]; then
        echo "Please run this script with sudo access.."
        exit 1
    fi
}

# Create the log directory if it doesn't exist yet.
mkdir -p $logs_folder

# ─────────────────────────────────────────────────────────────────────────────
# timestamp — Print the current date and time in "YYYY-MM-DD HH:MM:SS" format.
# Used to prefix every log line so issues can be traced back to a point in time.
# ─────────────────────────────────────────────────────────────────────────────
timestamp(){
    date "+%F %T"
}

# Log the script start time to both the terminal and the log file.
echo -e "$(timestamp) [INFO] ===== script started execution =====" | tee -a $logs_file

# ─────────────────────────────────────────────────────────────────────────────
# validate — Check the exit code of the previous command and log the result.
#   $1 — exit code (pass $? immediately after the command to check)
#   $2 — human-readable description of the step that was just attempted
# Exits the whole script on failure so errors are never silently ignored.
# ─────────────────────────────────────────────────────────────────────────────
validate(){
    if [ $? -ne 0 ]; then
        echo -e "$(timestamp) [ERROR] ${2}..${R}FAILED${N}" | tee -a $logs_file
        exit 1
    else
        echo -e "$(timestamp) [INFO] ${2}..${G}SUCCESS${N}" | tee -a $logs_file
    fi
}

# ─────────────────────────────────────────────────────────────────────────────
# nodejs_setup — Install Node.js 24 and the project's npm dependencies.
# Disables any previously enabled Node.js module stream, enables stream 24,
# installs Node.js via DNF, then runs `npm install` in the current directory
# (which must already be /app at call time).
# ─────────────────────────────────────────────────────────────────────────────
nodejs_setup(){
    dnf module disable nodejs -y &>> $logs_file
    dnf module enable nodejs:24 -y &>> $logs_file
    dnf install nodejs -y &>> $logs_file
    validate $? "Installing Nodejs"

    npm install &>> $logs_file
    validate $? "Installing dependencies"
}

# ─────────────────────────────────────────────────────────────────────────────
# java_setup — Install Maven 3.9 + Java 25, build the shipping JAR, and place
# it in /app.
#   1. Enables the maven:3.9 DNF module stream and installs Maven + JDK 25.
#   2. Sets Java 25 as the system default via `alternatives`.
#   3. Writes JAVA_HOME to /etc/profile.d so Maven picks it up.
#   4. Runs `mvn clean package` to compile and package the application.
#   5. Moves the resulting JAR to /app/shipping.jar.
# ─────────────────────────────────────────────────────────────────────────────
java_setup(){
    dnf module enable maven:3.9 -y &>> $logs_file
    dnf install maven java-25-openjdk-devel -y &>> $logs_file
    validate $? "Installing Maven and Java"

    alternatives --set java "/usr/lib/jvm/java-25-openjdk/bin/java"
    validate $? "Setting Java 25 as default Java version"

    # Write JAVA_HOME to a profile script so it persists across sessions and
    # is available to Maven during the build below.
    echo "export JAVA_HOME=$(dirname $(dirname $(readlink -f /usr/bin/java)))" > /etc/profile.d/java.sh
    source /etc/profile.d/java.sh
    echo $JAVA_HOME
    validate $? "Setting JAVA_HOME for maven"

    mvn clean package &>> $logs_file
    validate $? "Installing dependencies"

    mv target/shipping.jar shipping.jar
    validate $? "Moving shipping.jar file"
}

# ─────────────────────────────────────────────────────────────────────────────
# python_setup — Install Python 3.14 and the project's pip dependencies inside
# an isolated virtual environment under /app/.venv.
#   1. Installs Python 3.14 and its pip package via DNF.
#   2. Creates a venv at /app/.venv so dependencies don't pollute the system.
#   3. Installs packages listed in requirements.txt into the venv.
# ─────────────────────────────────────────────────────────────────────────────
python_setup(){
    dnf install python3.14 python3.14-pip -y &>> $logs_file
    validate $? "Installing Python 3.14"

    python3.14 -m venv /app/.venv &>> $logs_file
    validate $? "Creating virtual environment"

    /app/.venv/bin/pip install -r requirements.txt &>> $logs_file
    validate $? "Installing dependencies"
}

# ─────────────────────────────────────────────────────────────────────────────
# app_setup — Create the roboshop system user, wipe any old deployment, and
# download + unzip the latest application artifact into /app.
#   - The system user has no login shell and uses /app as its home directory.
#   - If the user already exists the creation step is skipped.
#   - The artifact URL is built from the global $app_name variable, which each
#     component script must set before sourcing common.sh.
# ─────────────────────────────────────────────────────────────────────────────
app_setup(){
    # Create the roboshop system user only if it doesn't already exist.
    id roboshop &>> $logs_file
    if [ $? -ne 0 ]; then
        useradd --system --home /app --shell /sbin/nologin --comment "roboshop system user" roboshop &>> $logs_file
        validate $? "Creating system user"
    else
        echo -e "$(timestamp) [INFO] System user roboshop already exist...${Y}SKIPPING${N}"
    fi

    # Remove any previous deployment so the new artifact is laid down cleanly.
    rm -rf /app
    validate $? "Removing old code"

    mkdir -p /app
    validate $? "Creating app directory"

    # Download the versioned ZIP artifact from the documentation repository.
    curl -L -o "/tmp/$app_name.zip" "https://raw.githubusercontent.com/daws-92s/roboshop-documentation/refs/heads/main/artifacts/$app_name-v4.zip" &>> $logs_file
    validate $? "Downloading $app_name"

    cd /app
    unzip "/tmp/$app_name.zip" &>> $logs_file
    validate $? "Unzipping $app_name"
}

# ─────────────────────────────────────────────────────────────────────────────
# systemd_setup — Install and start the systemd service unit for a component.
#   1. Replaces the DOMAIN_NAME placeholder in the .service template with the
#      actual domain ($domain_name must be set by the calling script).
#   2. Copies the unit file to /etc/systemd/system/.
#   3. Reloads systemd, enables the service for auto-start on boot, and starts
#      it immediately.
# ─────────────────────────────────────────────────────────────────────────────
systemd_setup(){
    # Substitute the domain placeholder in the service file template in-place.
    sed -i "s/DOMAIN_NAME/$domain_name/g" "$scripts_dir/$app_name.service"
    cp "$scripts_dir/$app_name.service" /etc/systemd/system/$app_name.service

    systemctl daemon-reload &>> $logs_file
    systemctl enable $app_name &>> $logs_file
    systemctl start $app_name &>> $logs_file
    validate $? "Starting and enabling $app_name"
}

# ─────────────────────────────────────────────────────────────────────────────
# restart — Restart a running component service (e.g. after a config change).
# ─────────────────────────────────────────────────────────────────────────────
restart(){
    systemctl restart $app_name
    validate $? "Restarting $app_name"
}

# ─────────────────────────────────────────────────────────────────────────────
# total_time — Log the total elapsed time and mark the script as complete.
# $SECONDS is a Bash built-in that counts seconds since the shell started,
# which here equals the script's wall-clock runtime.
# ─────────────────────────────────────────────────────────────────────────────
total_time(){
    echo -e "$(timestamp) [INFO] Script completed in $SECONDS seconds" | tee -a $logs_file
    echo -e "$(timestamp) [INFO] ==== Script completed Execution =====" | tee -a $logs_file    
}
