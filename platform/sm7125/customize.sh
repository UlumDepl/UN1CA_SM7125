#!/usr/bin/env bash
# Copyright (c) 2026 UlumDepl
# SPDX-License-Identifier: GPL-3.0-or-later

# Platform-wide runtime fixes for Snapdragon 725G (sm7125) devices.
# Sourced by scripts/make_rom.sh after firmware extraction and patch application.

: "${WORK_DIR:?WORK_DIR is not set}"
: "${FW_DIR:?FW_DIR is not set}"
: "${SOURCE_FIRMWARE:?SOURCE_FIRMWARE is not set}"

# Persist foreground-boost cgroup.procs permissions in init.target.rc so the
# foreground-boost cpuset can be managed by system without a boot-time race.
SET_FOREGROUND_BOOST_PERMS()
{
    local RC_FILE="$1"

    if [ ! -f "$RC_FILE" ]; then
        LOGW "Missing init script: ${RC_FILE//$WORK_DIR\//}"
        return 0
    fi

    if grep -qF "chown system system /dev/stune/foreground-boost/cgroup.procs" "$RC_FILE"; then
        LOG "- foreground-boost permissions already present in init.target.rc"
        return 0
    fi

    awk '
        /^[[:space:]]*on[[:space:]]+init([[:space:]]|$)/ { in_init = 1; print; next }
        in_init && /^[[:space:]]*on[[:space:]]/ { in_init = 0; print; next }
        in_init && !inserted && /foreground-boost/ {
            match($0, /^[[:space:]]*/)
            indent = substr($0, 1, RLENGTH)
            print
            print indent "chown system system /dev/stune/foreground-boost/cgroup.procs"
            print indent "chmod 0664 /dev/stune/foreground-boost/cgroup.procs"
            print indent "chown system system /dev/cpuset/foreground-boost/cgroup.procs"
            print indent "chmod 0664 /dev/cpuset/foreground-boost/cgroup.procs"
            inserted = 1
            next
        }
        { print }
    ' "$RC_FILE" > "${RC_FILE}.tmp" && mv "${RC_FILE}.tmp" "$RC_FILE"
}

# Restore FrameBooster libpenguin.so from the donor system partition when the
# build output does not ship it.
SET_LIBPENGUIN_FROM_DONOR()
{
    local FW_DONOR_SYS="$FW_DIR/${SOURCE_FIRMWARE/\//_}/system"
    local LIB_PATH

    for LIB_PATH in "system/lib/libpenguin.so" "system/lib64/libpenguin.so"; do
        if [ -f "$FW_DONOR_SYS/$LIB_PATH" ]; then
            ADD_TO_WORK_DIR "$SOURCE_FIRMWARE" "system" "$LIB_PATH" 0 0 644 "u:object_r:system_lib_file:s0"
        else
            LOGW "Donor file not found: $FW_DONOR_SYS/$LIB_PATH"
        fi
    done
}

# Enable Wi-Fi Direct by clearing p2p_disabled in the vendor wpa_supplicant overlay.
SET_WIFI_DIRECT()
{
    local WPA_SUPPLICANT_OVERLAY="$WORK_DIR/vendor/etc/wifi/wpa_supplicant_overlay.conf"

    if [ ! -f "$WPA_SUPPLICANT_OVERLAY" ]; then
        LOGW "Missing wpa_supplicant overlay: ${WPA_SUPPLICANT_OVERLAY//$WORK_DIR\//}"
        return 0
    fi

    if grep -qF "p2p_disabled=0" "$WPA_SUPPLICANT_OVERLAY"; then
        LOG "- Wi-Fi Direct already enabled"
        return 0
    fi

    LOG "- Enabling Wi-Fi Direct (p2p_disabled=0)"
    sed -i 's/p2p_disabled=1/p2p_disabled=0/g' "$WPA_SUPPLICANT_OVERLAY"
}

# Allow platform/system/priv apps to read vendor_display_prop properties (API 30).
SET_VENDOR_DISPLAY_PROP_SELINUX()
{
    local VENDOR_SEPOLICY_CIL="$WORK_DIR/vendor/etc/selinux/vendor_sepolicy.cil"

    if [ ! -f "$VENDOR_SEPOLICY_CIL" ]; then
        LOGW "Missing vendor sepolicy: ${VENDOR_SEPOLICY_CIL//$WORK_DIR\//}"
        return 0
    fi

    if grep -qF "platform_app_30_0 vendor_display_prop" "$VENDOR_SEPOLICY_CIL"; then
        LOG "- vendor_display_prop allow rules already present"
        return 0
    fi

    LOG "- Allowing vendor_display_prop reads for platform/system/priv apps"
    cat >> "$VENDOR_SEPOLICY_CIL" <<'EOF'
(allow platform_app_30_0 vendor_display_prop (file (read getattr map open)))
(allow system_app_30_0 vendor_display_prop (file (read getattr map open)))
(allow priv_app_30_0 vendor_display_prop (file (read getattr map open)))
EOF
}

SET_FOREGROUND_BOOST_PERMS "$WORK_DIR/vendor/etc/init/hw/init.target.rc"
SET_LIBPENGUIN_FROM_DONOR
SET_WIFI_DIRECT
SET_VENDOR_DISPLAY_PROP_SELINUX
