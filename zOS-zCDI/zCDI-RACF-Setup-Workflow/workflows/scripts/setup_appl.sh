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
# Phase 3a/3b: APPL Pre-flight Checks + RDEFINE APPL (merged)
#
# CYR Liberty RACF Setup
#
# This script merges Phase 3a (check_appl.sh) and Phase 3b (add_appl.rexx)
# into a single z/OSMF step submitted as TSO-UNIX-shell.
#
# Flow:
#   Part 1: Run all pre-flight checks (same logic as check_appl.sh)
#           If ANY check fails -> print RACF-PREFLIGHT-FAILED and exit 4
#   Part 2: Only reached if ALL checks pass
#           RDEFINE APPL, SETROPTS CLASSACT(APPL),
#           PERMIT admin group / user group / WSGUEST user,
#           SETROPTS RACLIST(APPL) REFRESH
#
# Variables consumed:
#   CYR_SAF_PREFIX     - Liberty SAF profile prefix (e.g. CYRZLIB)
#   CYR_WSGUEST_USERID - WSGUEST unauthenticated user ID
#   CYR_ADMIN_GROUP    - Application admin RACF group
#   CYR_USER_GROUP     - Application user RACF group
#
# NOTE: The WSGUEST PERMIT is MANDATORY.
#       Without it Liberty refuses all unauthenticated requests
#       and ICH408I floods the RACF SMF log.
#
# successPattern = "Phase 3 APPL complete"
# failedPattern  = "RACF-APPL-EXISTS"
#                  "RACF-WSGUEST-MISSING"
#                  "RACF-GROUP-MISSING"
#                  "RACF-RDEFINE-FAILED"
#                  "RACF-PREFLIGHT-FAILED"
#--------------------------------------------------------------------

SAF_PREFIX="${instance-CYR_SAF_PREFIX}"
WSGUEST_USER="${instance-CYR_WSGUEST_USERID}"
ADMIN_GRP="${instance-CYR_ADMIN_GROUP}"
USER_GRP="${instance-CYR_USER_GROUP}"

RCFILE="/tmp/setupappl_rc_$$.txt"
FAIL=0
APPL_CONFLICTS=""
MISSING_IDS=""

echo "  ========================================"
echo "    Phase 3 APPL: Pre-flight + Creation"
echo "  ========================================"
echo "    SAF Prefix     : $SAF_PREFIX"
echo "    WSGUEST User   : $WSGUEST_USER"
echo "    Admin Group    : $ADMIN_GRP"
echo "    User Group     : $USER_GRP"
echo "  ========================================"

# ================================================================
# PART 1 — PRE-FLIGHT CHECKS
# ================================================================

# ----------------------------------------------------------------
# Check 1: APPL profile - must NOT exist (CYR-specific)
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 1] APPL profile (must be absent - CYR-specific)"
echo "  ----------------------------------------"

tsocmd "RLIST APPL $SAF_PREFIX NOGENERIC"
echo $? > "$RCFILE"
APPL_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$APPL_RC" = "0" ]; then
    echo "    APPL($SAF_PREFIX) : ALREADY EXISTS - unexpected"
    echo "    WARNING: This profile should not exist before this step runs."
    echo "    This profile name belongs to this CYR Liberty instance."
    echo "    Verify it is safe to remove before deleting it."
    echo "    If it is a leftover from a previous run, remove it manually"
    echo "    then retry this step."
    APPL_CONFLICTS="$APPL_CONFLICTS $SAF_PREFIX"
    FAIL=1
elif [ "$APPL_RC" = "4" ]; then
    echo "    APPL($SAF_PREFIX) : absent - OK, will be created"
else
    echo "    APPL($SAF_PREFIX) : RACF ERROR (RC=$APPL_RC)"
    APPL_CONFLICTS="$APPL_CONFLICTS $SAF_PREFIX"
    FAIL=1
fi

# ----------------------------------------------------------------
# Check 2: WSGUEST user must EXIST (needed for PERMIT)
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 2] WSGUEST user must exist (needed for APPL PERMIT)"
echo "  ----------------------------------------"

tsocmd "LISTUSER $WSGUEST_USER"
echo $? > "$RCFILE"
WSG_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$WSG_RC" = "0" ]; then
    echo "    $WSGUEST_USER : EXISTS - OK"
elif [ "$WSG_RC" = "4" ]; then
    echo "    $WSGUEST_USER : MISSING - operator action required"
    echo "    WSGUEST user must exist before this step can PERMIT it."
    echo "    Ensure Phase 1 WSGUEST completed successfully."
    MISSING_IDS="$MISSING_IDS $WSGUEST_USER"
    FAIL=1
else
    echo "    $WSGUEST_USER : RACF ERROR (RC=$WSG_RC)"
    MISSING_IDS="$MISSING_IDS $WSGUEST_USER"
    FAIL=1
fi

# ----------------------------------------------------------------
# Check 3: Admin and User groups must EXIST (locked from Phase 1a)
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 3] Admin and User groups must exist (locked from Phase 1a)"
echo "  ----------------------------------------"

for PAIR in "$ADMIN_GRP:Admin group" \
            "$USER_GRP:User group"; do
    GRP=$(echo "$PAIR" | cut -d: -f1)
    LBL=$(echo "$PAIR"  | cut -d: -f2)

    tsocmd "LISTGRP $GRP"
    echo $? > "$RCFILE"
    GRP_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$GRP_RC" = "0" ]; then
        echo "    $LBL ($GRP) : EXISTS - OK"
    elif [ "$GRP_RC" = "4" ]; then
        echo "    $LBL ($GRP) : MISSING - operator action required"
        echo "    This group must exist before this step can PERMIT it."
        echo "    Ensure Phase 1a completed successfully."
        MISSING_IDS="$MISSING_IDS $GRP"
        FAIL=1
    else
        echo "    $LBL ($GRP) : RACF ERROR (RC=$GRP_RC)"
        MISSING_IDS="$MISSING_IDS $GRP"
        FAIL=1
    fi
done

# ----------------------------------------------------------------
# Pre-flight result — fail here if any check failed
# ----------------------------------------------------------------
echo ""
echo "  ========================================"
echo "    PRE-FLIGHT SUMMARY"
echo "  ========================================"

if [ "$FAIL" = "1" ]; then
    echo "    RESULT   : FAILED - one or more checks did not pass"
    echo "    ACTION   : Correct issues below and re-run this step"

    if [ -n "$APPL_CONFLICTS" ]; then
        for PROF in $APPL_CONFLICTS; do
            echo "      $PROF : EXISTS - verify and remove manually if safe"
        done
    fi
    if [ -n "$MISSING_IDS" ]; then
        for ID in $MISSING_IDS; do
            echo "      $ID : MISSING - ensure earlier phases completed"
        done
    fi
    echo "  ========================================"
    echo ""
    for PROF in $APPL_CONFLICTS; do
        echo "RACF-APPL-EXISTS: $PROF already exists - verify before proceeding."
    done
    for ID in $MISSING_IDS; do
        if [ "$ID" = "$WSGUEST_USER" ]; then
            echo "RACF-WSGUEST-MISSING: $ID not found in RACF."
        else
            echo "RACF-GROUP-MISSING: $ID not found in RACF."
        fi
    done
    echo "RACF-PREFLIGHT-FAILED: One or more pre-flight checks failed. See details above."
    exit 4
fi

echo "    RESULT         : ALL CLEAR — proceeding to APPL profile creation"
echo "    APPL profile   : absent - will be created"
echo "    WSGUEST user   : present - PERMIT ready"
echo "    Admin group    : present - PERMIT ready"
echo "    User group     : present - PERMIT ready"
echo "  ========================================"

# ================================================================
# PART 2 — RDEFINE APPL + PERMITs
# (only reached if ALL pre-flight checks passed)
# ================================================================
echo ""
echo "  ========================================"
echo "    Phase 3 APPL: Creating APPL Profile and Permits"
echo "  ========================================"

CREATE_FAIL=0

# ----------------------------------------------------------------
# RDEFINE APPL
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step A: RDEFINE APPL $SAF_PREFIX UACC(NONE)"
echo "  ----------------------------------------"

tsocmd "RDEFINE APPL $SAF_PREFIX UACC(NONE)"
echo $? > "$RCFILE"
DEF_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$DEF_RC" = "0" ]; then
    echo "    RDEFINE APPL $SAF_PREFIX : OK (RC=0)"
else
    echo "    RDEFINE APPL $SAF_PREFIX : FAILED (RC=$DEF_RC)"
    CREATE_FAIL=1
fi

# ----------------------------------------------------------------
# SETROPTS CLASSACT(APPL)
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step B: SETROPTS CLASSACT(APPL)"
echo "  ----------------------------------------"

tsocmd "SETROPTS CLASSACT(APPL)"
echo $? > "$RCFILE"
SET_RC=$(cat "$RCFILE")
rm -f "$RCFILE"
echo "    SETROPTS CLASSACT(APPL) : RC=$SET_RC"

# ----------------------------------------------------------------
# PERMITs — admin group, user group, WSGUEST user (MANDATORY)
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step C: PERMIT $SAF_PREFIX CLASS(APPL)"
echo "    NOTE: WSGUEST PERMIT is MANDATORY"
echo "  ----------------------------------------"

for PAIR in "$ADMIN_GRP:Admin group" \
            "$USER_GRP:User group" \
            "$WSGUEST_USER:WSGUEST user (MANDATORY)"; do
    ID=$(echo "$PAIR" | cut -d: -f1)
    LBL=$(echo "$PAIR" | cut -d: -f2)

    tsocmd "PERMIT $SAF_PREFIX CLASS(APPL) ID($ID) ACCESS(READ)"
    echo $? > "$RCFILE"
    PERM_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$PERM_RC" = "0" ]; then
        echo "    PERMIT $ID ($LBL) : OK (RC=0)"
    else
        echo "    PERMIT $ID ($LBL) : FAILED (RC=$PERM_RC)"
        CREATE_FAIL=1
    fi
done

# ----------------------------------------------------------------
# SETROPTS RACLIST(APPL) REFRESH
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step D: SETROPTS RACLIST(APPL) REFRESH"
echo "  ----------------------------------------"

tsocmd "SETROPTS RACLIST(APPL) REFRESH"
echo $? > "$RCFILE"
SET_RC=$(cat "$RCFILE")
rm -f "$RCFILE"
echo "    SETROPTS RACLIST(APPL) REFRESH : RC=$SET_RC"

# ----------------------------------------------------------------
# Final summary
# ----------------------------------------------------------------
echo ""
echo "  ========================================"
echo "    FINAL SUMMARY"
echo "  ========================================"

if [ "$CREATE_FAIL" = "1" ]; then
    echo "    RESULT : APPL PROFILE CREATION FAILED"
    echo "    ACTION : Review errors above"
    echo "  ========================================"
    echo ""
    echo "RACF-RDEFINE-FAILED: APPL profile creation or PERMIT failed. See output above."
    exit 8
fi

echo "    RESULT         : APPL PROFILE CREATED AND PERMITS APPLIED"
echo "    APPL Profile   : $SAF_PREFIX UACC(NONE)"
echo "    PERMIT         : $ADMIN_GRP, $USER_GRP, $WSGUEST_USER ACCESS(READ)"
echo "    RACLIST        : Refreshed"
echo "  ========================================"
echo ""
echo "Phase 3 APPL complete. APPL profile created and permits applied."
exit 0
