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
# Phase 3c/3d: EJBROLE Pre-flight Checks + RDEFINE EJBROLE (merged)
#
# CYR Liberty RACF Setup
#
# This script merges Phase 3c (check_ejbrole.sh) and Phase 3d (add_ejbrole.rexx)
# into a single z/OSMF step submitted as TSO-UNIX-shell.
#
# Flow:
#   Part 1: Run all pre-flight checks (same logic as check_ejbrole.sh)
#           If ANY check fails -> print RACF-PREFLIGHT-FAILED and exit 4
#   Part 2: Only reached if ALL checks pass
#           SETROPTS GENERIC(EJBROLE)
#           RDEFINE EJBROLE ADMIN + PERMIT admin group
#           RDEFINE EJBROLE USER  + PERMIT user group + admin group (READ on USER too)
#           SETROPTS RACLIST(EJBROLE) REFRESH
#
# Variables consumed:
#   CYR_SAF_PREFIX  - Liberty SAF profile prefix (e.g. CYRZLIB)
#   CYR_APPL_NAME   - Liberty application name (e.g. CDIAPP)
#   CYR_ADMIN_GROUP - Application admin RACF group
#   CYR_USER_GROUP  - Application user RACF group
#
# successPattern = "Phase 3 EJBROLE complete"
# failedPattern  = "RACF-EJBROLE-EXISTS"
#                  "RACF-GROUP-MISSING"
#                  "RACF-RDEFINE-FAILED"
#                  "RACF-PREFLIGHT-FAILED"
#--------------------------------------------------------------------

SAF_PREFIX="${instance-CYR_SAF_PREFIX}"
APPL_NAME="${instance-CYR_APPL_NAME}"
ADMIN_GRP="${instance-CYR_ADMIN_GROUP}"
USER_GRP="${instance-CYR_USER_GROUP}"

ADMIN_PROF="${SAF_PREFIX}.${APPL_NAME}.ADMIN"
USER_PROF="${SAF_PREFIX}.${APPL_NAME}.USER"

RCFILE="/tmp/setupejb_rc_$$.txt"
FAIL=0
EJB_CONFLICTS=""
MISSING_GRPS=""

echo "  ========================================"
echo "    Phase 3 EJBROLE: Pre-flight + Creation"
echo "  ========================================"
echo "    SAF Prefix   : $SAF_PREFIX"
echo "    Appl Name    : $APPL_NAME"
echo "    ADMIN profile: $ADMIN_PROF"
echo "    USER profile : $USER_PROF"
echo "    Admin Group  : $ADMIN_GRP"
echo "    User Group   : $USER_GRP"
echo "  ========================================"

# ================================================================
# PART 1 — PRE-FLIGHT CHECKS
# ================================================================

# ----------------------------------------------------------------
# Check 1: EJBROLE ADMIN profile - must NOT exist (CYR-specific)
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 1] EJBROLE ADMIN profile (must be absent - CYR-specific)"
echo "  ----------------------------------------"

tsocmd "RLIST EJBROLE $ADMIN_PROF NOGENERIC"
echo $? > "$RCFILE"
ADMIN_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$ADMIN_RC" = "0" ]; then
    echo "    EJBROLE($ADMIN_PROF) : ALREADY EXISTS - unexpected"
    echo "    WARNING: This profile should not exist before this step runs."
    echo "    Verify it is safe to remove before deleting it."
    echo "    If it is a leftover from a previous run, remove it manually"
    echo "    then retry this step."
    EJB_CONFLICTS="$EJB_CONFLICTS $ADMIN_PROF"
    FAIL=1
elif [ "$ADMIN_RC" = "4" ]; then
    echo "    EJBROLE($ADMIN_PROF) : absent - OK, will be created"
else
    echo "    EJBROLE($ADMIN_PROF) : RACF ERROR (RC=$ADMIN_RC)"
    EJB_CONFLICTS="$EJB_CONFLICTS $ADMIN_PROF"
    FAIL=1
fi

# ----------------------------------------------------------------
# Check 2: EJBROLE USER profile - must NOT exist (CYR-specific)
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 2] EJBROLE USER profile (must be absent - CYR-specific)"
echo "  ----------------------------------------"

tsocmd "RLIST EJBROLE $USER_PROF NOGENERIC"
echo $? > "$RCFILE"
USER_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$USER_RC" = "0" ]; then
    echo "    EJBROLE($USER_PROF) : ALREADY EXISTS - unexpected"
    echo "    WARNING: This profile should not exist before this step runs."
    echo "    Verify it is safe to remove before deleting it."
    echo "    If it is a leftover from a previous run, remove it manually"
    echo "    then retry this step."
    EJB_CONFLICTS="$EJB_CONFLICTS $USER_PROF"
    FAIL=1
elif [ "$USER_RC" = "4" ]; then
    echo "    EJBROLE($USER_PROF) : absent - OK, will be created"
else
    echo "    EJBROLE($USER_PROF) : RACF ERROR (RC=$USER_RC)"
    EJB_CONFLICTS="$EJB_CONFLICTS $USER_PROF"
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
        MISSING_GRPS="$MISSING_GRPS $GRP"
        FAIL=1
    else
        echo "    $LBL ($GRP) : RACF ERROR (RC=$GRP_RC)"
        MISSING_GRPS="$MISSING_GRPS $GRP"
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

    if [ -n "$EJB_CONFLICTS" ]; then
        for PROF in $EJB_CONFLICTS; do
            echo "      $PROF : EXISTS - verify and remove manually if safe"
        done
    fi
    if [ -n "$MISSING_GRPS" ]; then
        for GRP in $MISSING_GRPS; do
            echo "      $GRP : MISSING - ensure Phase 1a completed"
        done
    fi
    echo "  ========================================"
    echo ""
    for PROF in $EJB_CONFLICTS; do
        echo "RACF-EJBROLE-EXISTS: $PROF already exists - verify before proceeding."
    done
    for GRP in $MISSING_GRPS; do
        echo "RACF-GROUP-MISSING: $GRP not found in RACF."
    done
    echo "RACF-PREFLIGHT-FAILED: One or more pre-flight checks failed. See details above."
    exit 4
fi

echo "    RESULT          : ALL CLEAR — proceeding to EJBROLE profile creation"
echo "    EJBROLE ADMIN   : absent - will be created"
echo "    EJBROLE USER    : absent - will be created"
echo "    Admin group     : present - PERMIT ready"
echo "    User group      : present - PERMIT ready"
echo "  ========================================"

# ================================================================
# PART 2 — RDEFINE EJBROLE + PERMITs
# (only reached if ALL pre-flight checks passed)
# ================================================================
echo ""
echo "  ========================================"
echo "    Phase 3 EJBROLE: Creating Profiles and Permits"
echo "  ========================================"

CREATE_FAIL=0

# ----------------------------------------------------------------
# SETROPTS GENERIC(EJBROLE)
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step A: SETROPTS GENERIC(EJBROLE)"
echo "  ----------------------------------------"

tsocmd "SETROPTS GENERIC(EJBROLE)"
echo $? > "$RCFILE"
SET_RC=$(cat "$RCFILE")
rm -f "$RCFILE"
echo "    SETROPTS GENERIC(EJBROLE) : RC=$SET_RC"

# ----------------------------------------------------------------
# RDEFINE EJBROLE ADMIN + PERMIT admin group
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step B: RDEFINE EJBROLE $ADMIN_PROF"
echo "  ----------------------------------------"

tsocmd "RDEFINE EJBROLE $ADMIN_PROF UACC(NONE)"
echo $? > "$RCFILE"
DEF_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$DEF_RC" = "0" ]; then
    echo "    RDEFINE EJBROLE $ADMIN_PROF : OK (RC=0)"
    tsocmd "PERMIT $ADMIN_PROF CLASS(EJBROLE) ID($ADMIN_GRP) ACCESS(READ)"
    echo $? > "$RCFILE"
    PERM_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
    echo "    PERMIT $ADMIN_GRP (Admin group) : RC=$PERM_RC"
    if [ "$PERM_RC" != "0" ]; then CREATE_FAIL=1; fi
else
    echo "    RDEFINE EJBROLE $ADMIN_PROF : FAILED (RC=$DEF_RC)"
    CREATE_FAIL=1
fi

# ----------------------------------------------------------------
# RDEFINE EJBROLE USER + PERMIT user group + admin group
# Admin group also gets READ on USER — allows admin to access all user endpoints
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step C: RDEFINE EJBROLE $USER_PROF"
echo "  ----------------------------------------"

tsocmd "RDEFINE EJBROLE $USER_PROF UACC(NONE)"
echo $? > "$RCFILE"
DEF_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$DEF_RC" = "0" ]; then
    echo "    RDEFINE EJBROLE $USER_PROF : OK (RC=0)"
    tsocmd "PERMIT $USER_PROF CLASS(EJBROLE) ID($USER_GRP) ACCESS(READ)"
    echo $? > "$RCFILE"
    PERM_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
    echo "    PERMIT $USER_GRP (User group) : RC=$PERM_RC"
    if [ "$PERM_RC" != "0" ]; then CREATE_FAIL=1; fi

    tsocmd "PERMIT $USER_PROF CLASS(EJBROLE) ID($ADMIN_GRP) ACCESS(READ)"
    echo $? > "$RCFILE"
    PERM_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
    echo "    PERMIT $ADMIN_GRP (Admin group on USER) : RC=$PERM_RC"
    if [ "$PERM_RC" != "0" ]; then CREATE_FAIL=1; fi
else
    echo "    RDEFINE EJBROLE $USER_PROF : FAILED (RC=$DEF_RC)"
    CREATE_FAIL=1
fi

# ----------------------------------------------------------------
# SETROPTS RACLIST(EJBROLE) REFRESH
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step D: SETROPTS RACLIST(EJBROLE) REFRESH"
echo "  ----------------------------------------"

tsocmd "SETROPTS RACLIST(EJBROLE) REFRESH"
echo $? > "$RCFILE"
SET_RC=$(cat "$RCFILE")
rm -f "$RCFILE"
echo "    SETROPTS RACLIST(EJBROLE) REFRESH : RC=$SET_RC"

# ----------------------------------------------------------------
# Final summary
# ----------------------------------------------------------------
echo ""
echo "  ========================================"
echo "    FINAL SUMMARY"
echo "  ========================================"

if [ "$CREATE_FAIL" = "1" ]; then
    echo "    RESULT : EJBROLE PROFILE CREATION FAILED"
    echo "    ACTION : Review errors above"
    echo "  ========================================"
    echo ""
    echo "RACF-RDEFINE-FAILED: EJBROLE profile creation or PERMIT failed. See output above."
    exit 8
fi

echo "    RESULT         : EJBROLE PROFILES CREATED AND PERMITS APPLIED"
echo "    EJBROLE ADMIN  : $ADMIN_PROF — PERMIT $ADMIN_GRP"
echo "    EJBROLE USER   : $USER_PROF — PERMIT $USER_GRP + $ADMIN_GRP"
echo "    RACLIST        : Refreshed"
echo "  ========================================"
echo ""
echo "Phase 3 EJBROLE complete. EJBROLE profiles created and permits applied."
exit 0
