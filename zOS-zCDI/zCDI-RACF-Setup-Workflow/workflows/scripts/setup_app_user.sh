#!/bin/sh
#
# /*                                                                   */
# /* Copyright 2026 IBM Corp.                                          */
# /*                                                                   */
# /* Licensed under the Apache License, Version 2.0 (the "License");   */
# /* you may not use this file except in compliance with the License.  */
# /* You may obtain a copy of the License at                           */
# /*                                                                   */
# /* http://www.apache.org/licenses/LICENSE-2.0                        */
# /*                                                                   */
# /* Unless required by applicable law or agreed to in writing,        */
# /* software distributed under the License is distributed on an       */
# /* "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND,      */
# /* either express or implied. See the License for the specific       */
# /* language governing permissions and limitations under the License. */
# /*                                                                   */
#--------------------------------------------------------------------
# Phase 7c/7d: App User Pre-flight Checks + CONNECT (merged)
#
# CYR Liberty RACF Setup
#
# This script merges Phase 7c (check_app_user.sh) and Phase 7d (add_app_user.rexx)
# into a single z/OSMF step submitted as TSO-UNIX-shell.
#
# Flow:
#   Part 1: Run all pre-flight checks (same logic as check_app_user.sh)
#           LISTUSER output saved to temp file for Check 3 group connection test.
#           If ANY check fails -> print RACF-PREFLIGHT-FAILED and exit 4
#   Part 2: Only reached if ALL checks pass
#           CONNECT app user to user group
#           LISTUSER verify connection
#
# Variables consumed:
#   CYR_APP_USERID  - App end user ID to onboard
#   CYR_USER_GROUP  - Liberty user group
#
# successPattern = "Phase 7 App User complete"
# failedPattern  = "RACF-USER-GROUP-NOT-FOUND"
#                  "RACF-APP-USER-NOT-FOUND"
#                  "RACF-APP-USER-ALREADY-CONNECTED"
#                  "RACF-CONNECT-FAILED"
#                  "RACF-PREFLIGHT-FAILED"
#--------------------------------------------------------------------

APP_USER="${instance-CYR_APP_USERID}"
USER_GROUP="${instance-CYR_USER_GROUP}"

RCFILE="/tmp/setupappusr_rc_$$.txt"
LISTFILE="/tmp/setupappusr_list_$$.txt"
FAIL=0
MISSING_GROUP=""
MISSING_USER=""
ALREADY_CONNECTED=""

echo "  ========================================"
echo "    Phase 7 App User: Pre-flight + Connect"
echo "  ========================================"
echo "    App User       : $APP_USER"
echo "    User Group     : $USER_GROUP"
echo "  ========================================"
echo ""
echo "  PURPOSE: Verify then connect $APP_USER to $USER_GROUP."
echo "  Members of $USER_GROUP receive the Liberty EJBROLE USER role."

# ================================================================
# PART 1 — PRE-FLIGHT CHECKS
# ================================================================

# ----------------------------------------------------------------
# Check 1: User group must exist
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 1] User group must exist"
echo "  ----------------------------------------"
echo ""

tsocmd "LISTGRP $USER_GROUP OMVS"
echo $? > "$RCFILE"
GRP_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$GRP_RC" = "0" ]; then
    echo "    $USER_GROUP : FOUND - OK"
elif [ "$GRP_RC" = "4" ]; then
    echo "    $USER_GROUP : NOT FOUND - FAIL"
    echo "      Action: Phase 1a must complete before Phase 7."
    MISSING_GROUP="$USER_GROUP"
    FAIL=1
else
    echo "    $USER_GROUP : RACF ERROR (RC=$GRP_RC) - FAIL"
    MISSING_GROUP="$USER_GROUP"
    FAIL=1
fi

# ----------------------------------------------------------------
# Check 2: App user must exist in RACF
# Save LISTUSER output for Check 3 group connection test
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 2] App user must exist in RACF"
echo "  ----------------------------------------"
echo "  Note: This workflow connects existing users only."
echo "  If the user does not exist, create it in RACF first."
echo ""

tsocmd "LISTUSER $APP_USER" > "$LISTFILE" 2>&1
echo $? > "$RCFILE"
USR_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

cat "$LISTFILE"

if [ "$USR_RC" = "0" ]; then
    echo "    $APP_USER : FOUND - OK"
elif [ "$USR_RC" = "4" ]; then
    echo "    $APP_USER : NOT FOUND - FAIL"
    echo "      Action: Define user $APP_USER in RACF first, then re-run."
    MISSING_USER="$APP_USER"
    FAIL=1
else
    echo "    $APP_USER : RACF ERROR (RC=$USR_RC) - FAIL"
    MISSING_USER="$APP_USER"
    FAIL=1
fi

# ----------------------------------------------------------------
# Check 3: User must not already be connected to user group
# Reuses LISTFILE saved in Check 2 — no duplicate LISTUSER call
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 3] User must not already be connected to user group"
echo "  ----------------------------------------"
echo ""

if [ "$USR_RC" = "0" ]; then
    if grep -i "GROUP=$USER_GROUP" "$LISTFILE" > /dev/null 2>&1; then
        echo "    $APP_USER already connected to $USER_GROUP : ALREADY CONNECTED - FAIL"
        echo "      Action: User is already onboarded. Nothing to do."
        ALREADY_CONNECTED="$APP_USER"
        FAIL=1
    else
        echo "    $APP_USER not connected to $USER_GROUP : OK - will be connected"
    fi
else
    echo "    Skipped - user not found in Check 2"
fi

rm -f "$LISTFILE"

# ----------------------------------------------------------------
# Pre-flight result — fail here if any check failed
# ----------------------------------------------------------------
echo ""
echo "  ========================================"
echo "    PRE-FLIGHT SUMMARY"
echo "  ========================================"

if [ "$FAIL" = "1" ]; then
    echo "    RESULT   : FAILED - pre-flight checks did not pass"
    echo "    ACTION   : Fix all issues below before re-running this step"
    echo "  ========================================"
    echo ""
    if [ -n "$MISSING_GROUP" ]; then
        echo "RACF-USER-GROUP-NOT-FOUND: Group '$USER_GROUP' not found - Phase 1a must complete first."
    fi
    if [ -n "$MISSING_USER" ]; then
        echo "RACF-APP-USER-NOT-FOUND: User '$APP_USER' not found - define in RACF first."
    fi
    if [ -n "$ALREADY_CONNECTED" ]; then
        echo "RACF-APP-USER-ALREADY-CONNECTED: User '$APP_USER' already connected to '$USER_GROUP'."
    fi
    echo "RACF-PREFLIGHT-FAILED: One or more pre-flight checks failed. See details above."
    exit 4
fi

echo "    RESULT         : ALL CLEAR — proceeding to CONNECT"
echo "    User Group     : $USER_GROUP present"
echo "    App User       : $APP_USER present, not yet connected"
echo "  ========================================"

# ================================================================
# PART 2 — CONNECT APP USER TO USER GROUP
# (only reached if ALL pre-flight checks passed)
# ================================================================
echo ""
echo "  ========================================"
echo "    Phase 7 App User: Connecting User to Group"
echo "  ========================================"
echo ""
echo "  ----------------------------------------"
echo "    CONNECT $APP_USER GROUP($USER_GROUP)"
echo "  ----------------------------------------"

tsocmd "CONNECT $APP_USER GROUP($USER_GROUP)"
echo $? > "$RCFILE"
CONN_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$CONN_RC" = "0" ]; then
    echo "    CONNECT : OK (RC=0)"
else
    echo "    CONNECT : FAILED (RC=$CONN_RC)"
    echo ""
    echo "RACF-CONNECT-FAILED: CONNECT $APP_USER GROUP($USER_GROUP) failed. See output above."
    exit 8
fi

# Verify connection
echo ""
echo "  ----------------------------------------"
echo "    Verify connection with LISTUSER"
echo "  ----------------------------------------"

tsocmd "LISTUSER $APP_USER"

echo ""
echo "  ========================================"
echo "    FINAL SUMMARY"
echo "  ========================================"
echo "    RESULT         : APP USER CONNECTED"
echo "    $APP_USER connected to $USER_GROUP"
echo "    EJBROLE USER role granted in Liberty application"
echo "  ========================================"
echo ""
echo "Phase 7 App User complete. $APP_USER connected to $USER_GROUP."
exit 0
