#!/bin/bash
#
# restore.sh — "Tahoe Zero" Maximally Aggressive Cleanup for macOS 16 (Tahoe)
#
# VERY IMPORTANT:
# - This script is intentionally destructive. It disables MANY macOS features,
#   background daemons, analytics, indexing, and continuity services.
# - Expect: iCloud/Desktop & Documents sync broken, Spotlight search degraded,
#   App Store/iCloud/Push/Continuity features partially or fully disabled.
# - Run this ONLY if you understand the consequences. No dry-run mode here by user request.
#
# Usage:
#   sudo ./restore.sh
#
set -euo pipefail

# --- PRE-FLIGHT & SUDO ---
# Ensure we have an active sudo session and keep it alive while the script runs.
if [[ $EUID -ne 0 ]]; then
  echo "This script requires sudo for many operations. You will be prompted."
fi
sudo -v
( while true; do sudo -n true; sleep 60; kill -0 "$$" || exit; done ) 2>/dev/null &
KEEPALIVE_PID=$!
trap 'kill ${KEEPALIVE_PID} 2>/dev/null || true; echo; echo "DONE. Recommended: reboot to ensure disabled services do not respawn."' EXIT

UID_VAR=$(id -u)
BACKUP_DIR="$HOME/.config/tahoe-backups"
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

# Minimal backups (hosts + domain exports) — useful even if you don't care about rollback
HOSTS_BACKUP="$BACKUP_DIR/hosts-$(date +%s).bak"
sudo cp /etc/hosts "$HOSTS_BACKUP" || true
chmod 600 "$HOSTS_BACKUP" || true
echo "Hosts backed up to: $HOSTS_BACKUP"

# Export a set of preference domains we will touch (best-effort)
export_domain() {
  domain="$1"
  out="$BACKUP_DIR/${domain//./_}_$(date +%s).plist"
  defaults export "$domain" "$out" 2>/dev/null || true
}
for d in NSGlobalDomain com.apple.dock com.apple.screencapture com.apple.Safari com.apple.finder com.apple.systempreferences com.apple.appleseed.FeedbackAssistant com.apple.WindowManager; do
  export_domain "$d"
done

# Helper wrappers
run() { # run a command, echo it first
  echo "+ $*"
  eval "$@"
}

run_sudo() { # run with sudo in a subshell
  echo "+ sudo $*"
  sudo bash -c "$*"
}

# ---------------------------------------------------------------------------
# SECTION: UI & ANIMATIONS — make macOS feel instant and remove visual "glitter"
# ---------------------------------------------------------------------------
echo
echo "=== UI & Animations ==="

run "defaults write NSGlobalDomain NSAutomaticWindowAnimationsEnabled -bool false"
run "defaults write NSGlobalDomain NSWindowResizeTime -float 0.001"
run "defaults write com.apple.dock expose-animation-duration -float 0"
run "defaults write com.apple.dock springboard-show-duration -int 0"
run "defaults write com.apple.dock springboard-hide-duration -int 0"
run "defaults write com.apple.dock mineffect -string 'scale'"
run "defaults write com.apple.dock no-bouncing -bool true"
run "defaults write com.apple.dock autohide-delay -float 0"
run "defaults write com.apple.dock autohide-time-modifier -float 0"
run "defaults write com.apple.dock show-recents -bool false"
run "defaults write com.apple.controlcenter NSWindowShowSnapBack -bool false"
run "defaults write -g NSWindowSnapDelay -float 0"
run "defaults write com.apple.UniversalAccess reduceTransparency -bool true"

# ---------------------------------------------------------------------------
# SECTION: Window Manager, Stage Manager, Widgets
# ---------------------------------------------------------------------------
echo
echo "=== Window Manager / Stage Manager / Widgets ==="

run "defaults write com.apple.WindowManager AppWindowGroupingBehavior -int 0"
run "defaults write com.apple.shell.stage-manager.enabled -bool false"
run "defaults write com.apple.widgets.allow-widgets -bool false"
run "defaults write com.apple.WindowManager StandardHideWidgets -bool true"
run "defaults write com.apple.WindowManager EnableStandardClickToShowDesktop -bool false"

# ---------------------------------------------------------------------------
# SECTION: Keyboard & Text Input — fix double-characters and disable "helpful" features
# ---------------------------------------------------------------------------
echo
echo "=== Keyboard & Text Input ==="

# Conservative values to avoid double-typing issues on some hardware
run "defaults write NSGlobalDomain InitialKeyRepeat -int 15"
run "defaults write NSGlobalDomain KeyRepeat -int 2"
run "defaults write NSGlobalDomain ApplePressAndHoldEnabled -bool false"
run "defaults write NSGlobalDomain NSAutomaticSpellingCorrectionEnabled -bool false"
run "defaults write NSGlobalDomain NSAutomaticQuoteSubstitutionEnabled -bool false"
run "defaults write NSGlobalDomain NSAutomaticDashSubstitutionEnabled -bool false"
run "defaults write NSGlobalDomain NSAutomaticCapitalizationEnabled -bool false"
run "defaults write NSGlobalDomain NSAutomaticPeriodSubstitutionEnabled -bool false"

# ---------------------------------------------------------------------------
# SECTION: Screenshots & Latency
# ---------------------------------------------------------------------------
echo
echo "=== Screenshots & Latency ==="

run "defaults write com.apple.screencapture show-thumbnail -bool false"
run "mkdir -p \"$HOME/Desktop/Screenshots\""
run "defaults write com.apple.screencapture location -string \"$HOME/Desktop/Screenshots\""

# ---------------------------------------------------------------------------
# SECTION: Siri, Predictive Text, and Apple Intelligence daemons
# ---------------------------------------------------------------------------
echo
echo "=== Siri & Apple Intelligence daemons ==="

# Disable Siri help/agent (best-effort)
run_sudo "launchctl disable user/$UID_VAR/com.apple.Siri.agent || true"
run "defaults write com.apple.Siri SiriHelpEnabled -bool false"

# Disable inline predictive text
run "defaults write -g NSAutomaticInlinePredictionEnabled -bool false"

# Prevent macOS from auto-reordering Spaces
run "defaults write com.apple.dock mru-spaces -bool false"

# Aggressively disable known intelligence/gen AI daemons (2026 Tahoe labels)
labels_gui=(com.apple.generativeexperiencesd com.apple.intelligenceplatformd com.apple.intelligencecontextd com.apple.WritingToolsDelegateService com.apple.visualintelligenced)
for label in "${labels_gui[@]}"; do
  echo "Attempting to disable gui/$UID_VAR/$label (best-effort)"
  run_sudo "launchctl disable gui/$UID_VAR/$label || true"
  run_sudo "launchctl bootout gui/$UID_VAR/$label 2>/dev/null || true"
done

# Also try to disable system/user agents that often back these features
run_sudo "launchctl disable user/$UID_VAR/com.apple.Siri.agent || true"
run_sudo "launchctl bootout user/$UID_VAR/com.apple.Siri.agent 2>/dev/null || true"

# ---------------------------------------------------------------------------
# SECTION: Telemetry, Feedback, Crash Reporter, Screen Time, Game Center, etc.
# ---------------------------------------------------------------------------
echo
echo "=== Telemetry / Feedback / Crash Reporter / Screen Time ==="

run "defaults write com.apple.appleseed.FeedbackAssistant Autogather -bool false"
run "defaults write com.apple.CrashReporter DialogType -string 'none'"

# Screen Time (system and user)
run_sudo "launchctl disable system/com.apple.screentime || true"
run "launchctl disable user/$UID_VAR/com.apple.screentime || true"

# Game Center
run "launchctl disable user/$UID_VAR/com.apple.gamed || true"

# Attempt to disable common telemetry/analysis daemons (best-effort, labels vary by macOS version)
telemetry_labels=(com.apple.photoanalysisd com.apple.mediaanalysisd com.apple.sociallayerd com.apple.triald com.apple.tipsd com.apple.analyticsd com.apple.coreduetd com.apple.suggestd com.apple.corespotlightd)
for t in "${telemetry_labels[@]}"; do
  echo "Disabling telemetry/analysis: $t (best-effort)"
  run_sudo "launchctl disable gui/$UID_VAR/$t || true"
  run_sudo "launchctl bootout gui/$UID_VAR/$t 2>/dev/null || true"
  run "launchctl disable user/$UID_VAR/$t || true"
  run "launchctl bootout user/$UID_VAR/$t 2>/dev/null || true"
done

# ---------------------------------------------------------------------------
# SECTION: Spotlight (indexing) — AGGRESSIVE: completely stops indexing
# ---------------------------------------------------------------------------
echo
echo "=== Spotlight indexing (AGGRESSIVE: DISABLE) ==="
# WARNING: Disabling Spotlight breaks Cmd+Space app search and many conveniences.
# Uncomment the next line only if you want to fully disable Spotlight indexing.
# run_sudo "mdutil -a -i off"
# If you choose to disable the menu icon:
# run "defaults write com.apple.Spotlight 'NSStatusItem Visible Item-0' -bool false"

# ---------------------------------------------------------------------------
# SECTION: Software Update & Notification Nags
# ---------------------------------------------------------------------------
echo
echo "=== Software Update & Notification Nags ==="
run_sudo "defaults write /Library/Preferences/com.apple.SoftwareUpdate AutomaticCheckEnabled -bool false || true"
run_sudo "defaults write /Library/Preferences/com.apple.SoftwareUpdate AutomaticDownload -bool false || true"
run_sudo "defaults write /Library/Preferences/com.apple.SoftwareUpdate CriticalUpdateInstall -bool false || true"
run "defaults write com.apple.systempreferences AttentionPrefBundleIDs -array"

# ---------------------------------------------------------------------------
# SECTION: Finder & Filesystem tweaks
# ---------------------------------------------------------------------------
echo
echo "=== Finder & Filesystem tweaks ==="
run "chflags nohidden ~/Library"  # reveal user's Library
run "defaults write com.apple.finder FXEnableExtensionChangeWarning -bool false"
run "defaults write com.apple.desktopservices DSDontWriteNetworkStores -bool true"
run "defaults write com.apple.desktopservices DSDontWriteUSBStores -bool true"
run "defaults write NSGlobalDomain AppleShowAllExtensions -bool true"

# ---------------------------------------------------------------------------
# SECTION: Safari & WebKit behavior
# ---------------------------------------------------------------------------
echo
echo "=== Safari & WebKit tweaks ==="
run "defaults write com.apple.Safari WebKitPreferences.highlightsEnabled -bool false"
run "defaults write com.apple.Safari ShowHighlightsInOverview -bool false"
run "defaults write com.apple.Safari PreloadTopHit -bool false"
run "defaults write com.apple.Safari NSUserNotificationAlertStyle -string 'none' || true"

# ---------------------------------------------------------------------------
# SECTION: Handoff / Universal Clipboard / Universal Control / Continuity
# ---------------------------------------------------------------------------
echo
echo "=== Handoff / Universal Clipboard / Universal Control ==="
run "defaults write com.apple.coreservices.useractivityd ClipboardSharingEnabled -bool false"
run "defaults write com.apple.coreservices.useractivityd SyncUserActivity -bool false"
run "defaults write com.apple.universalcontrol Disable -bool true"

# ---------------------------------------------------------------------------
# SECTION: iCloud / Cloud Daemons — EXTREMELY DESTRUCTIVE (commented out)
# ---------------------------------------------------------------------------
echo
echo "=== iCloud / cloudd / bird (EXTREMELY DESTRUCTIVE) ==="
# The following *will break iCloud*, Desktop & Documents sync, Photos, Keychain, etc.
# They are intentionally commented out. UNCOMMENT to disable iCloud daemons if you want full removal.
#
# run_sudo "launchctl disable user/${UID_VAR}/com.apple.bird || true"
# run_sudo "launchctl bootout user/${UID_VAR}/com.apple.bird 2>/dev/null || true"
# run_sudo "launchctl disable user/${UID_VAR}/com.apple.cloudd || true"
# run_sudo "launchctl bootout user/${UID_VAR}/com.apple.cloudd 2>/dev/null || true"

# ---------------------------------------------------------------------------
# SECTION: Other system daemons / experiment & suggestions (best-effort)
# ---------------------------------------------------------------------------
echo
echo "=== Other system daemons and experiments (best-effort) ==="
others=(com.apple.trustd com.apple.triald com.apple.remotemanagement com.apple.coreservicesd com.apple.spindump)
for x in "${others[@]}"; do
  echo "Attempting to disable $x (may be restricted by SIP/System policies)"
  run_sudo "launchctl disable system/$x || true"
  run_sudo "launchctl disable gui/$UID_VAR/$x || true"
  run_sudo "launchctl bootout system/$x 2>/dev/null || true"
  run_sudo "launchctl bootout gui/$UID_VAR/$x 2>/dev/null || true"
done

# ---------------------------------------------------------------------------
# SECTION: HOSTS-based network blocking (conservative)
# ---------------------------------------------------------------------------
echo
echo "=== Hosts-based blocking (conservative telemetry list) ==="
cat > /tmp/tahoe_blocklist.$$ <<'EOF'
# Tahoe Telemetry Block
0.0.0.0 metrics.apple.com
0.0.0.0 api.smoot.apple.com
0.0.0.0 ocsp.apple.com
0.0.0.0 iadcs.apple.com
EOF

# Append only if not already present
if ! grep -Fq "# Tahoe Telemetry Block" /etc/hosts; then
  sudo sh -c "cat /tmp/tahoe_blocklist.$$ >> /etc/hosts"
  echo "Appended Tahoe telemetry block to /etc/hosts"
else
  echo "Tahoe hosts block already present in /etc/hosts"
fi
rm -f /tmp/tahoe_blocklist.$$

# ---------------------------------------------------------------------------
# SECTION: PF anchor (kernel-level blocking) — resolves hostnames now to IPs
# ---------------------------------------------------------------------------
echo
echo "=== PF anchor creation (table-based; resolves hostnames now) ==="
PF_ANCHOR_NAME="com.tahoe.zero"
PF_ANCHOR_FILE="/etc/pf.anchors/$PF_ANCHOR_NAME"

{
  echo "table <tahoe> persist"
  # Resolve current IPs for hostnames
  for h in metrics.apple.com diagnostics.apple.com api.smoot.apple.com iadcs.apple.com ocsp.apple.com; do
    if command -v dig >/dev/null 2>&1; then
      addrs=$(dig +short "$h" | grep -Eo '([0-9]{1,3}\.){3}[0-9]{1,3}' || true)
    elif command -v host >/dev/null 2>&1; then
      addrs=$(host "$h" | awk '/has address/ {print $4}' || true)
    else
      addrs=""
    fi
    for ip in $addrs; do
      echo "add <tahoe> $ip"
    done
  done
  echo "block out quick proto { tcp udp } from any to <tahoe>"
} | sudo tee "$PF_ANCHOR_FILE" >/dev/null

echo "PF anchor written to $PF_ANCHOR_FILE"
# Load PF anchor now (aggressive). If you want to avoid changing packet filter state, comment out the next two lines.
run_sudo "pfctl -a $PF_ANCHOR_NAME -f $PF_ANCHOR_FILE || true"
run_sudo "pfctl -e || true"

# ---------------------------------------------------------------------------
# FINAL: Restart UI and relevant services so preferences take effect
# ---------------------------------------------------------------------------
echo
echo "=== Restarting UI subsystems and services ==="
for app in "Finder" "Dock" "SystemUIServer" "WindowManager" "ControlCenter" "NotificationCenter"; do
  run "killall $app >/dev/null 2>&1 || true"
done

# Ensure SystemUIServer restart to apply screencapture location
run "killall SystemUIServer >/dev/null 2>&1 || true"

echo
echo "Aggressive cleanup complete."
echo "Strongly recommended: reboot to ensure disabled agents do not respawn."
echo "BACKUPS (hosts & some domain plists) are in: $BACKUP_DIR (permissions 700)"
