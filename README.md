# RoboShop v2 — Shell Automation

Bash scripts to install and configure all components of the [RoboShop] e-commerce application on RHEL/AlmaLinux servers.

---

## Architecture

RoboShop is a microservices application. Each component runs on its own server and must be installed in the order below, since later components depend on earlier ones being available.

| # | Script | Component | Runtime | Role |
|---|--------|-----------|---------|------|
| 1 | `01-mongodb.sh` | MongoDB | — | Product catalogue database |
| 2 | `02-redis.sh` | Redis 7 | — | Session / cart cache |
| 3 | `03-mysql.sh` | MySQL 8.4 | — | Shipping & user data |
| 4 | `04-rabbitmq.sh` | RabbitMQ | Erlang | Async messaging (payments) |
| 5 | `05-catalogue.sh` | Catalogue | Node.js 24 | Product listing API |
| 6 | `06-user.sh` | User | Node.js 24 | User accounts API |
| 7 | `07-cart.sh` | Cart | Node.js 24 | Shopping cart API |
| 8 | `08-shipping.sh` | Shipping | Java 25 / Maven 3.9 | Shipping cost API |
| 9 | `09-payment.sh` | Payment | Python 3.14 | Payment processing API |
| 10 | `10-frontend.sh` | Frontend | Nginx 1.26 | Web UI + reverse proxy |

---

## Prerequisites

- RHEL 9 / AlmaLinux 9 (or compatible) on each server.
- Each script must be run as **root** (or via `sudo`).
- All servers must be reachable by hostname using the convention `<component>.<domain>` (e.g. `mongodb.roboshop.internal`). Set the `domain_name` variable before running any app-tier script.
- The scripts directory must be your working directory when you run a script, because companion `.service` files and `mongo.repo`/`rabbitmq.repo` are looked up relative to it.

---

## Usage

```bash
# Clone the repo onto each server
git clone <repo-url>
cd shell-roboshop-v2

# Set your internal domain (required for app-tier scripts)
export domain_name=roboshop.internal

# Run the relevant script for that server (must be root)
sudo bash 01-mongodb.sh
```

Run each numbered script on its designated server, following the table order.

---

## Repository Structure

```
shell-roboshop-v2/
├── common.sh            # Shared functions sourced by every script
├── 01-mongodb.sh        # MongoDB install
├── 02-redis.sh          # Redis install
├── 03-mysql.sh          # MySQL install
├── 04-rabbitmq.sh       # RabbitMQ install
├── 05-catalogue.sh      # Catalogue service install
├── 06-user.sh           # User service install
├── 07-cart.sh           # Cart service install
├── 08-shipping.sh       # Shipping service install
├── 09-payment.sh        # Payment service install
├── 10-frontend.sh       # Frontend (Nginx) install
├── catalogue.service    # systemd unit — catalogue
├── cart.service         # systemd unit — cart
├── user.service         # systemd unit — user
├── shipping.service     # systemd unit — shipping
├── payment.service      # systemd unit — payment
├── mongo.repo           # MongoDB DNF repository definition
├── rabbitmq.repo        # RabbitMQ DNF repository definition
└── roboshop.conf        # Nginx reverse-proxy config for all services
```

### `common.sh`

All component scripts source `common.sh` for:

- **`check_root`** — exits early if not running as root.
- **`validate`** — checks the previous command's exit code and logs `SUCCESS` or `FAILED` (with color), then exits on failure.
- **`timestamp`** — returns `YYYY-MM-DD HH:MM:SS` for log prefixes.
- **`app_setup`** — creates the `roboshop` system user, wipes `/app`, downloads and unzips the component artifact.
- **`nodejs_setup`** — switches the DNF Node.js module stream to 24 and runs `npm install`.
- **`java_setup`** — installs Maven 3.9 + JDK 25, sets `JAVA_HOME`, builds the JAR with `mvn clean package`.
- **`python_setup`** — installs Python 3.14, creates a venv at `/app/.venv`, installs `requirements.txt`.
- **`systemd_setup`** — substitutes `DOMAIN_NAME` in the `.service` template, copies it to `/etc/systemd/system/`, then enables and starts the service.
- **`restart`** — restarts the component's systemd service.
- **`total_time`** — logs total elapsed seconds and marks script completion.

---

## Logging

Every script writes timestamped logs to `/var/log/roboshop/<script-name>.log`. All command output is redirected there; only validation results and key status messages are printed to the terminal.

---

## Component Notes

| Component | Notable steps |
|-----------|--------------|
| **MongoDB** | Binds to `0.0.0.0` (remote connections enabled) after install. |
| **Redis** | Binds to `0.0.0.0`, disables protected-mode for cluster access. |
| **MySQL** | Sets root password to `RoboShop@1` via `mysql_secure_installation`. |
| **RabbitMQ** | Creates a `roboshop` user with full permissions on the default vhost. Skips creation if the user already exists. |
| **Catalogue** | Installs `mongodb-mongosh`, connects to MongoDB, and loads product master data if the collection is empty. |
| **Shipping** | Installs MySQL client, loads city master data and app-user SQL if not already present. |
| **Frontend** | Installs Nginx 1.26, deploys the frontend ZIP, and copies `roboshop.conf` as the reverse-proxy config. |
