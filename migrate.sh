#!/bin/bash
# migrate.sh - Find and migrate secrets to Bitwarden
# Usage: ./migrate.sh [--dry-run]

set -e

DRY_RUN=false
[[ "$1" == "--dry-run" ]] && DRY_RUN=true

BW="${BW:-bw}"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo "================================"
echo "Bitwarden Secrets Migration"
echo "================================"
echo ""

# Check prerequisites
if ! command -v $BW &> /dev/null; then
    echo -e "${RED}Error: Bitwarden CLI not found${NC}"
    echo "Install: wget -q 'https://github.com/bitwarden/clients/releases/download/cli-v2025.1.0/bw-linux-2025.1.0.zip' -O /tmp/bw.zip && unzip /tmp/bw.zip -d ~/.local/bin"
    exit 1
fi

# Check login status
STATUS=$($BW status 2>/dev/null | grep -o '"status":"[^"]*"' | cut -d'"' -f4)
if [[ "$STATUS" == "unauthenticated" ]]; then
    echo -e "${RED}Error: Not logged in. Run: bw login${NC}"
    exit 1
elif [[ "$STATUS" == "locked" ]]; then
    echo -e "${YELLOW}Vault is locked. Unlocking...${NC}"
    echo "Enter your master password:"
    export BW_SESSION=$($BW unlock --raw)
fi

echo -e "${GREEN}Vault unlocked${NC}"
echo ""

# Arrays to store found secrets
declare -a ENV_FILES
declare -a SSH_KEYS
declare -a SECRET_DIRS

# ============================================
# PHASE 1: Discovery
# ============================================
echo "Phase 1: Discovering secrets..."
echo ""

# Find .env files
echo "  Scanning for .env files..."
while IFS= read -r -d '' file; do
    # Skip node_modules, .git, etc
    [[ "$file" == *"node_modules"* ]] && continue
    [[ "$file" == *".git"* ]] && continue
    [[ "$file" == *".example"* ]] && continue
    ENV_FILES+=("$file")
done < <(find ~ -maxdepth 5 -name ".env" -o -name ".env.local" -o -name ".env.production" 2>/dev/null | tr '\n' '\0')

echo "    Found ${#ENV_FILES[@]} .env files"

# Find SSH keys
echo "  Scanning for SSH keys..."
if [[ -d ~/.ssh ]]; then
    while IFS= read -r file; do
        [[ "$file" == *.pub ]] && continue
        [[ -f "$file" ]] && SSH_KEYS+=("$file")
    done < <(find ~/.ssh -maxdepth 1 -name "id_*" -o -name "*.key" -o -name "*.pem" 2>/dev/null)
fi
echo "    Found ${#SSH_KEYS[@]} SSH keys"

# Find common secret directories
echo "  Scanning for secret directories..."
for dir in ~/.secrets ~/secrets ~/.credentials ~/credentials; do
    [[ -d "$dir" ]] && SECRET_DIRS+=("$dir")
done
echo "    Found ${#SECRET_DIRS[@]} secret directories"

echo ""

# ============================================
# PHASE 2: Preview
# ============================================
echo "Phase 2: Preview"
echo ""

echo "=== .env Files ==="
for file in "${ENV_FILES[@]}"; do
    project=$(basename $(dirname "$file"))
    echo "  $project: $file"
done
echo ""

echo "=== SSH Keys ==="
for file in "${SSH_KEYS[@]}"; do
    echo "  $(basename "$file"): $file"
done
echo ""

echo "=== Secret Directories ==="
for dir in "${SECRET_DIRS[@]}"; do
    echo "  $dir"
    ls -1 "$dir" 2>/dev/null | sed 's/^/    /'
done
echo ""

if [[ "$DRY_RUN" == true ]]; then
    echo -e "${YELLOW}Dry run complete. Run without --dry-run to migrate.${NC}"
    exit 0
fi

# ============================================
# PHASE 3: Create Folders
# ============================================
echo "Phase 3: Creating Bitwarden folders..."

create_folder() {
    local name="$1"
    existing=$($BW list folders 2>/dev/null | grep -o "\"name\":\"$name\"" || true)
    if [[ -z "$existing" ]]; then
        echo '{"name":"'"$name"'"}' | $BW encode | $BW create folder 2>/dev/null
        echo "  Created: $name"
    else
        echo "  Exists: $name"
    fi
}

create_folder "Global"
create_folder "SSH Keys"
create_folder "Infrastructure"

# Create project folders
for file in "${ENV_FILES[@]}"; do
    project=$(basename $(dirname "$file"))
    create_folder "Projects/$project"
done

echo ""

# ============================================
# PHASE 4: Migration
# ============================================
echo "Phase 4: Migrating secrets..."
echo ""

# Get folder IDs
get_folder_id() {
    $BW list folders 2>/dev/null | grep -o "{[^}]*\"name\":\"$1\"[^}]*}" | grep -o '"id":"[^"]*"' | cut -d'"' -f4
}

# Migrate .env files as secure notes
echo "=== Migrating .env files ==="
for file in "${ENV_FILES[@]}"; do
    project=$(basename $(dirname "$file"))
    folder_id=$(get_folder_id "Projects/$project")

    # Read file content, escape for JSON
    content=$(cat "$file" | sed 's/\\/\\\\/g' | sed 's/"/\\"/g' | sed ':a;N;$!ba;s/\n/\\n/g')

    item_name="$project - Environment"

    # Check if already exists
    existing=$($BW list items --search "$item_name" 2>/dev/null | grep -o "\"name\":\"$item_name\"" || true)
    if [[ -n "$existing" ]]; then
        echo "  Skip (exists): $item_name"
        continue
    fi

    # Create secure note
    json='{"type":2,"name":"'"$item_name"'","folderId":"'"$folder_id"'","secureNote":{"type":0},"notes":"'"$content"'"}'
    echo "$json" | $BW encode | $BW create item 2>/dev/null > /dev/null
    echo -e "  ${GREEN}Migrated:${NC} $item_name"
done
echo ""

# Migrate SSH keys as secure notes
echo "=== Migrating SSH keys ==="
ssh_folder_id=$(get_folder_id "SSH Keys")
for file in "${SSH_KEYS[@]}"; do
    key_name=$(basename "$file")
    content=$(cat "$file" | sed 's/\\/\\\\/g' | sed 's/"/\\"/g' | sed ':a;N;$!ba;s/\n/\\n/g')

    item_name="SSH Key - $key_name"

    existing=$($BW list items --search "$item_name" 2>/dev/null | grep -o "\"name\":\"$item_name\"" || true)
    if [[ -n "$existing" ]]; then
        echo "  Skip (exists): $item_name"
        continue
    fi

    json='{"type":2,"name":"'"$item_name"'","folderId":"'"$ssh_folder_id"'","secureNote":{"type":0},"notes":"'"$content"'"}'
    echo "$json" | $BW encode | $BW create item 2>/dev/null > /dev/null
    echo -e "  ${GREEN}Migrated:${NC} $item_name"
done
echo ""

# Migrate secret directory files
echo "=== Migrating secret directories ==="
global_folder_id=$(get_folder_id "Global")
for dir in "${SECRET_DIRS[@]}"; do
    for file in "$dir"/*; do
        [[ -f "$file" ]] || continue

        filename=$(basename "$file")
        content=$(cat "$file" | sed 's/\\/\\\\/g' | sed 's/"/\\"/g' | sed ':a;N;$!ba;s/\n/\\n/g')

        item_name="Secret - $filename"

        existing=$($BW list items --search "$item_name" 2>/dev/null | grep -o "\"name\":\"$item_name\"" || true)
        if [[ -n "$existing" ]]; then
            echo "  Skip (exists): $item_name"
            continue
        fi

        json='{"type":2,"name":"'"$item_name"'","folderId":"'"$global_folder_id"'","secureNote":{"type":0},"notes":"'"$content"'"}'
        echo "$json" | $BW encode | $BW create item 2>/dev/null > /dev/null
        echo -e "  ${GREEN}Migrated:${NC} $item_name"
    done
done
echo ""

# Sync
echo "Syncing..."
$BW sync 2>/dev/null

echo ""
echo -e "${GREEN}================================${NC}"
echo -e "${GREEN}Migration complete!${NC}"
echo -e "${GREEN}================================${NC}"
echo ""
echo "Next steps:"
echo "  1. Review items in Bitwarden web vault"
echo "  2. Delete local secret files (optional)"
echo "  3. Install bw-env helper: cp bw-env ~/.local/bin/"
