# Bitwarden4Claude

Access secrets in Claude Code without storing them in files.

## Why

- Secrets live in Bitwarden, not scattered across your machine
- Works on any machine after `bw login`
- Claude can access secrets only when you unlock
- Session expires when terminal closes

## Setup

### 1. Create account

Go to https://vault.bitwarden.com/#/register

### 2. Install CLI

```bash
wget -q "https://github.com/bitwarden/clients/releases/download/cli-v2025.1.0/bw-linux-2025.1.0.zip" -O /tmp/bw.zip
unzip /tmp/bw.zip -d ~/.local/bin && chmod +x ~/.local/bin/bw
```

### 3. Login

```bash
bw login
```

### 4. Migrate your secrets

Find and organize all secrets on your machine:

```bash
./migrate.sh
```

This script:
- Scans for .env files, API keys, SSH keys
- Creates organized folders in Bitwarden
- Migrates everything with proper labels

## Usage with Claude

**Option A: Give Claude your password**
```
Unlock bitwarden with password: MySecretPass123
```
Claude runs: `echo 'MySecretPass123' | bw unlock --raw`

**Option B: Copy session key from terminal**
```bash
bw unlock
# Copy the BW_SESSION value, paste to Claude
```

Then Claude can fetch any secret:
```bash
bw get password "GitHub Token"
bw get item "Project Env" | jq -r '.notes'
```

## Helper Script

Install `bw-env` for easier .env management:

```bash
cp bw-env ~/.local/bin/
chmod +x ~/.local/bin/bw-env
```

Usage:
```bash
bw-env list                    # List all items
bw-env get "My Project"        # Print env to stdout
bw-env pull "My Project"       # Write to .env
bw-env secret "API Key Name"   # Get single secret
```

## New Machine

```bash
# Install
wget -q "https://github.com/bitwarden/clients/releases/download/cli-v2025.1.0/bw-linux-2025.1.0.zip" -O /tmp/bw.zip
unzip /tmp/bw.zip -d ~/.local/bin && chmod +x ~/.local/bin/bw

# Login (once)
bw login

# Use
export BW_SESSION=$(bw unlock --raw)
bw-env pull "My Project"
```

## License

MIT
