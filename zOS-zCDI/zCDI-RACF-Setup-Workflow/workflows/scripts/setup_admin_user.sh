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
# Phase 7a/7b: Admin User Pre-flight Checks + CONNECT (merged)
#
# CYR Liberty RACF Setup
#
# This script merges Phase 7a (check_admin_user.sh) and Phase 7b (add_admin_user.rexx)
# into a single z/OSMF step submitted as TSO-UNIX-shell.
#
# Flow:
#   Part 1: Run all pre-flight checks (same logic as check_admin_user.sh)
#           LISTUSER output saved to temp file for Check 3 group connection test.
#           If ANY check fails -> print RACF-PREFLIGHT-FAILED and exit 4
#   Part 2: Only reached if ALL checks pass
#           CONNECT admin user to admin group
#           LISTUSER verify connection
#
# Variables consumed:
#   CYR_ADMIN_USERID - Admin end user ID to onboard
#   CYR_ADMIN_GROUP  - Liberty admin group
#
# successPattern = "Phase 7 Admin User complete"
# failedPattern  = "RACF-ADMIN-GROUP-NOT-FOUND"
#                  "RACF-ADMIN-USER-NOT-FOUND"
#                  "RACF-ADMIN-USER-ALREADY-CONNECTED"
#                  "RACF-CONNECT-FAILED"
#                  "RACF-PREFLIGHT-FAILED"
#--------------------------------------------------------------------

ADMIN_USER="${instance-CYR_ADMIN_USERID}"
ADMIN_GROUP="${instance-CYR_ADMIN_GROUP}"

RCFILE="/tmp/setupadmusr_rc_$$.txt"
LISTFILE="/tmp/setupadmusr_list_$$.txt"
FAIL=0
MISSING_GROUP=""
MISSING_USER=""
ALREADY_CONNECTED=""

echo "  ========================================"
echo "    Phase 7 Admin User: Pre-flight + Connect"
echo "  ========================================"
echo "    Admin User     : $ADMIN_USER"
echo "    Admin Group    : $ADMIN_GROUP"
echo "  ========================================"
echo ""
echo "  PURPOSE: Verify then connect $ADMIN_USER to $ADMIN_GROUP."
echo "  Members of $ADMIN_GROUP receive the Liberty EJBROLE ADMIN role."

# ================================================================
# PART 1 — PRE-FLIGHT CHECKS
# ================================================================

# ----------------------------------------------------------------
# Check 1: Admin group must exist
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 1] Admin group must exist"
echo "  ----------------------------------------"
echo ""

tsocmd "LISTGRP $ADMIN_GROUP OMVS"
echo $? > "$RCFILE"
GRP_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$GRP_RC" = "0" ]; then
    echo "    $ADMIN_GROUP : FOUND - OK"
elif [ "$GRP_RC" = "4" ]; then
    echo "    $ADMIN_GROUP : NOT FOUND - FAIL"
    echo "      Action: Phase 1a must complete before Phase 7."
    MISSING_GROUP="$ADMIN_GROUP"
    FAIL=1
else
    echo "    $ADMIN_GROUP : RACF ERROR (RC=$GRP_RC) - FAIL"
    MISSING_GROUP="$ADMIN_GROUP"
    FAIL=1
fi

# ----------------------------------------------------------------
# Check 2: Admin user must exist in RACF
# Save LISTUSER output for Check 3 group connection test
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 2] Admin user must exist in RACF"
echo "  ----------------------------------------"
echo "  Note: This workflow connects existing users only."
echo "  If the user does not exist, create it in RACF first."
echo ""

tsocmd "LISTUSER $ADMIN_USER" > "$LISTFILE" 2>&1
echo $? > "$RCFILE"
USR_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

cat "$LISTFILE"

if [ "$USR_RC" = "0" ]; then
    echo "    $ADMIN_USER : FOUND - OK"
elif [ "$USR_RC" = "4" ]; then
    echo "    $ADMIN_USER : NOT FOUND - FAIL"
    echo "      Action: Define user $ADMIN_USER in RACF first, then re-run."
    MISSING_USER="$ADMIN_USER"
    FAIL=1
else
    echo "    $ADMIN_USER : RACF ERROR (RC=$USR_RC) - FAIL"
    MISSING_USER="$ADMIN_USER"
    FAIL=1
fi

# ----------------------------------------------------------------
# Check 3: User must not already be connected to admin group
# Reuses LISTFILE saved in Check 2 — no duplicate LISTUSER call
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 3] User must not already be connected to admin group"
echo "  ----------------------------------------"
echo ""

if [ "$USR_RC" = "0" ]; then
    if grep -i "GROUP=$ADMIN_GROUP" "$LISTFILE" > /dev/null 2>&1; then
        echo "    $ADMIN_USER already connected to $ADMIN_GROUP : ALREADY CONNECTED - FAIL"
        echo "      Action: User is already onboarded as admin. Nothing to do."
        ALREADY_CONNECTED="$ADMIN_USER"
        FAIL=1
    else
        echo "    $ADMIN_USER not connected to $ADMIN_GROUP : OK - will be connected"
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
        echo "RACF-ADMIN-GROUP-NOT-FOUND: Group '$MISSING_GROUP' not found - Phase 1a must complete first."
    fi
    if [ -n "$MISSING_USER" ]; then
        echo "RACF-ADMIN-USER-NOT-FOUND: User '$MISSING_USER' not found - define in RACF first."
    fi
    if [ -n "$ALREADY_CONNECTED" ]; then
        echo "RACF-ADMIN-USER-ALREADY-CONNECTED: User '$ALREADY_CONNECTED' already connected to '$ADMIN_GROUP'."
    fi
    echo "RACF-PREFLIGHT-FAILED: One or more pre-flight checks failed. See details above."
    exit 4
fi

echo "    RESULT         : ALL CLEAR — proceeding to CONNECT"
echo "    Admin Group    : $ADMIN_GROUP present"
echo "    Admin User     : $ADMIN_USER present, not yet connected"
echo "  ========================================"

# ================================================================
# PART 2 — CONNECT ADMIN USER TO ADMIN GROUP
# (only reached if ALL pre-flight checks passed)
# ================================================================
echo ""
echo "  ========================================"
echo "    Phase 7 Admin User: Connecting User to Group"
echo "  ========================================"
echo ""
echo "  ----------------------------------------"
echo "    CONNECT $ADMIN_USER GROUP($ADMIN_GROUP)"
echo "  ----------------------------------------"

tsocmd "CONNECT $ADMIN_USER GROUP($ADMIN_GROUP)"
echo $? > "$RCFILE"
CONN_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$CONN_RC" = "0" ]; then
    echo "    CONNECT : OK (RC=0)"
else
    echo "    CONNECT : FAILED (RC=$CONN_RC)"
    echo ""
    echo "RACF-CONNECT-FAILED: CONNECT $ADMIN_USER GROUP($ADMIN_GROUP) failed. See output above."
    exit 8
fi

# Verify connection
echo ""
echo "  ----------------------------------------"
echo "    Verify connection with LISTUSER"
echo "  ----------------------------------------"

tsocmd "LISTUSER $ADMIN_USER"

echo ""
echo "  ========================================"
echo "    FINAL SUMMARY"
echo "  ========================================"
echo "    RESULT         : ADMIN USER CONNECTED"
echo "    $ADMIN_USER connected to $ADMIN_GROUP"
echo "    EJBROLE ADMIN role granted in Liberty application"
echo "  ========================================"
echo ""
echo "Phase 7 Admin User complete. $ADMIN_USER connected to $ADMIN_GROUP."
exit 0
