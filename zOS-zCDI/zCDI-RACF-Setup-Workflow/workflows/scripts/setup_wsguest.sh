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
# Phase 1e1/1e2/1f: WSGUEST Existence Check + Pre-flight + Creation (merged)
#
# CYR Liberty RACF Setup
#
# This script merges Phase 1e1 (check_wsguest_exists.sh),
# Phase 1e2 (check_wsguest_preflight.sh), and Phase 1f (add_wsguest.rexx)
# into a single z/OSMF step submitted as TSO-UNIX-shell.
#
# Flow:
#   Self-skip: If WSGUEST group AND user BOTH already exist in RACF
#              -> print already exists, exit 0 immediately
#   Part 1:    Pre-flight checks (same logic as check_wsguest_preflight.sh)
#              If ANY check fails -> print RACF-PREFLIGHT-FAILED and exit 4
#   Part 2:    Only reached if ALL checks pass
#              ADDGROUP WSGUEST then ADDUSER WSGUEST, verifies each
#
# Variables consumed:
#   CYR_SUPGROUP        - superior group (locked from Phase 1a)
#   CYR_WSGUEST_GROUP   - WSGUEST exclusive RACF group (must not exist)
#   CYR_WSGUEST_GID     - WSGUEST group OMVS GID (must be free)
#   CYR_WSGUEST_USERID  - WSGUEST user ID (must not exist)
#   CYR_WSGUEST_UID     - WSGUEST OMVS UID (must be free)
#   CYR_ANGEL_USERID    - Angel user ID (for clash check)
#   CYR_ANGEL_UID       - Angel OMVS UID (for clash check)
#   CYR_ANGEL_GID       - Angel GID (for clash check)
#   CYR_LIBERTY_USERID  - Liberty user ID (for clash check)
#   CYR_LIBERTY_UID     - Liberty OMVS UID (for clash check)
#   CYR_LIBERTY_GID     - Liberty GID (for clash check)
#   CYR_ADMIN_GID       - Admin GID (for clash check)
#   CYR_USER_GID        - User GID (for clash check)
#
# successPattern = "Phase 1 WSGUEST complete"
# failedPattern  = "RACF-WSGUEST-GID-IN-USE"
#                  "RACF-WSGUEST-USERID-CLASH"
#                  "RACF-WSGUEST-GID-CLASH"
#                  "RACF-ADDGROUP-FAILED"
#                  "RACF-ADDUSER-FAILED"
#                  "RACF-ERROR"
#                  "RACF-PREFLIGHT-FAILED"
#--------------------------------------------------------------------

OMVS_MODE="${instance-CYR_OMVS_MODE}"
HOME_PARENT="${instance-CYR_HOME_PARENT_DIR}"
SUPGROUP="${instance-CYR_SUPGROUP}"
WSGUEST_GRP="${instance-CYR_WSGUEST_GROUP}"
WSGUEST_GID="${instance-CYR_WSGUEST_GID}"
WSGUEST_USR="${instance-CYR_WSGUEST_USERID}"
WSGUEST_UID="${instance-CYR_WSGUEST_UID}"
ANGEL_USER="${instance-CYR_ANGEL_USERID}"
ANGEL_UID="${instance-CYR_ANGEL_UID}"
ANGEL_GID="${instance-CYR_ANGEL_GID}"
LIBERTY_USER="${instance-CYR_LIBERTY_USERID}"
LIBERTY_UID="${instance-CYR_LIBERTY_UID}"
LIBERTY_GID="${instance-CYR_LIBERTY_GID}"
ADMIN_GID="${instance-CYR_ADMIN_GID}"
USER_GID="${instance-CYR_USER_GID}"

RCFILE="/tmp/setupwsg_rc_$$.txt"
FAIL=0
GID_FAILURES=""

echo "  ========================================"
echo "    Phase 1 WSGUEST: Pre-flight + Creation"
echo "  ========================================"
echo "    OMVS Mode       : $OMVS_MODE"
echo "    Superior Group  : $SUPGROUP  (locked from Phase 1a)"
if [ "$OMVS_MODE" = "MANUAL" ]; then
echo "    WSGUEST Group   : $WSGUEST_GRP   GID=$WSGUEST_GID"
echo "    WSGUEST User    : $WSGUEST_USR   UID=$WSGUEST_UID"
else
echo "    WSGUEST Group   : $WSGUEST_GRP   GID=AUTO"
echo "    WSGUEST User    : $WSGUEST_USR   UID=AUTO"
fi
echo "  ========================================"

# ================================================================
# SELF-SKIP: If WSGUEST group AND user both already exist, nothing to do
# ================================================================
echo ""
echo "  [SELF-SKIP CHECK] Does WSGUEST already fully exist?"
echo "  ----------------------------------------"

tsocmd "LISTGRP $WSGUEST_GRP OMVS"
echo $? > "$RCFILE"
GRP_EXIST_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

tsocmd "LISTUSER $WSGUEST_USR"
echo $? > "$RCFILE"
USR_EXIST_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

echo ""
echo "    WSGUEST Group : $WSGUEST_GRP - $([ "$GRP_EXIST_RC" = "0" ] && echo "EXISTS" || echo "absent")"
echo "    WSGUEST User  : $WSGUEST_USR - $([ "$USR_EXIST_RC" = "0" ] && echo "EXISTS" || echo "absent")"

if [ "$GRP_EXIST_RC" = "0" ] && [ "$USR_EXIST_RC" = "0" ]; then
    echo "    OUTCOME       : Both already exist in RACF — no action needed"
    echo "  ========================================"
    echo ""
    echo "Phase 1 WSGUEST complete. WSGUEST group and user already exist — self-skipping."
    exit 0
fi

echo "    OUTCOME       : WSGUEST absent — proceeding to pre-flight checks"

# ================================================================
# PART 1 — PRE-FLIGHT CHECKS
# ================================================================

# ----------------------------------------------------------------
# Check 0: Duplicate input validation — no RACF calls needed
# WSGUEST GID/UID/user ID must not clash with Angel/Liberty values
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 0] Duplicate input validation"
echo "  ----------------------------------------"

DUP_FAIL=0

# MANUAL mode: WSGUEST GID and UID values must be provided
if [ "$OMVS_MODE" = "MANUAL" ]; then
    MISSING_IDS=""
    [ -z "$WSGUEST_GID" ] && MISSING_IDS="$MISSING_IDS CYR_WSGUEST_GID"
    [ -z "$WSGUEST_UID" ] && MISSING_IDS="$MISSING_IDS CYR_WSGUEST_UID"
    if [ -n "$MISSING_IDS" ]; then
        echo "    MISSING ID(s) : CYR_OMVS_MODE=MANUAL but these are empty:$MISSING_IDS"
        echo "    ACTION        : Provide WSGUEST GID and UID values when using MANUAL mode"
        echo ""
        echo "RACF-PREFLIGHT-FAILED: MANUAL mode requires WSGUEST GID and UID values. Correct inputs and retry."
        rm -f "$RCFILE"
        exit 4
    fi
    echo "    WSGUEST GID and UID provided : OK (MANUAL mode)"
fi

# Input sanity: group name and user ID must not be the same value
if [ "$WSGUEST_GRP" = "$WSGUEST_USR" ]; then
    echo "    INPUT ERROR: CYR_WSGUEST_GROUP and CYR_WSGUEST_USERID are both set to '$WSGUEST_GRP'"
    echo "    These must be different values — group name (e.g. WSGUESTG) and user ID (e.g. WSGUEST)"
    echo ""
    echo "RACF-PREFLIGHT-FAILED: CYR_WSGUEST_GROUP and CYR_WSGUEST_USERID cannot be the same value. Correct and retry."
    exit 4
fi

if [ "$WSGUEST_USR" = "$ANGEL_USER" ]; then
    echo "    CLASH: CYR_WSGUEST_USERID and CYR_ANGEL_USERID both = $WSGUEST_USR"
    DUP_FAIL=1
fi
if [ "$WSGUEST_USR" = "$LIBERTY_USER" ]; then
    echo "    CLASH: CYR_WSGUEST_USERID and CYR_LIBERTY_USERID both = $WSGUEST_USR"
    DUP_FAIL=1
fi
if [ "$WSGUEST_UID" = "$ANGEL_UID" ]; then
    echo "    CLASH: CYR_WSGUEST_UID and CYR_ANGEL_UID both = $WSGUEST_UID"
    DUP_FAIL=1
fi
if [ "$WSGUEST_UID" = "$LIBERTY_UID" ]; then
    echo "    CLASH: CYR_WSGUEST_UID and CYR_LIBERTY_UID both = $WSGUEST_UID"
    DUP_FAIL=1
fi

for PAIR in "$ANGEL_GID:CYR_ANGEL_GID" "$LIBERTY_GID:CYR_LIBERTY_GID" \
            "$ADMIN_GID:CYR_ADMIN_GID" "$USER_GID:CYR_USER_GID"; do
    EXISTING_GID=$(echo "$PAIR" | cut -d: -f1)
    EXISTING_LBL=$(echo "$PAIR" | cut -d: -f2)
    if [ "$WSGUEST_GID" = "$EXISTING_GID" ]; then
        echo "    CLASH: CYR_WSGUEST_GID and $EXISTING_LBL both = $WSGUEST_GID"
        DUP_FAIL=1
    fi
done

if [ "$DUP_FAIL" = "1" ]; then
    echo ""
    echo "  RESULT   : FAILED - input values clash with existing Phase 1 values"
    echo "  ACTION   : WSGUEST user ID, UID and GID must all differ from Angel/Liberty values"
    echo ""
    echo "RACF-PREFLIGHT-FAILED: WSGUEST input values clash with Phase 1 values. Correct and retry."
    rm -f "$RCFILE"
    exit 4
fi

echo "    WSGUEST user ID : no clash with Angel/Liberty user IDs"
echo "    WSGUEST UID     : no clash with Angel/Liberty UIDs"
echo "    WSGUEST GID     : no clash with Phase 1 group GIDs"

# ----------------------------------------------------------------
# Check 1: WSGUEST group must be ABSENT
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 1] WSGUEST group availability"
echo "  ----------------------------------------"

tsocmd "LISTGRP $WSGUEST_GRP OMVS"
echo $? > "$RCFILE"
GRP_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$GRP_RC" = "0" ]; then
    echo "    $WSGUEST_GRP : EXISTS (unexpected — verify and retry)"
    FAIL=1
elif [ "$GRP_RC" = "4" ]; then
    echo "    $WSGUEST_GRP : OK - absent, safe to create"
else
    echo "    $WSGUEST_GRP : RACF ERROR (RC=$GRP_RC)"
    FAIL=1
fi

# ----------------------------------------------------------------
# Check 2: WSGUEST GID must be FREE
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 2] WSGUEST GID availability"
echo "  ----------------------------------------"

if [ "$OMVS_MODE" = "AUTO" ]; then
    echo "    Skipped — AUTO mode, RACF assigns GID via AUTOGID"
else
    ALL_GRPS=$(tsocmd "LISTGRP * OMVS" 2>/dev/null)
    PADDED=$(printf "%010d" "$WSGUEST_GID")
    MATCH=$(echo "$ALL_GRPS" | grep "GID= $PADDED")

    if [ -n "$MATCH" ]; then
        echo "    CYR_WSGUEST_GID = $WSGUEST_GID : IN USE - already assigned to another group"
        GID_FAILURES="$WSGUEST_GID"
        FAIL=1
    else
        echo "    CYR_WSGUEST_GID = $WSGUEST_GID : OK - available"
    fi
fi

# ----------------------------------------------------------------
# Check 3: WSGUEST user ID must be ABSENT
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 3] WSGUEST user ID availability"
echo "  ----------------------------------------"

tsocmd "LISTUSER $WSGUEST_USR"
echo $? > "$RCFILE"
USR_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$USR_RC" = "0" ]; then
    echo "    $WSGUEST_USR : EXISTS (unexpected — verify and retry)"
    FAIL=1
elif [ "$USR_RC" = "4" ]; then
    echo "    $WSGUEST_USR : OK - absent, safe to create"
else
    echo "    $WSGUEST_USR : RACF ERROR (RC=$USR_RC)"
    FAIL=1
fi

# ----------------------------------------------------------------
# Pre-flight result — fail here if any check failed
# ----------------------------------------------------------------
echo ""
echo "  ========================================"
echo "    PRE-FLIGHT SUMMARY"
echo "  ========================================"

if [ "$FAIL" = "1" ]; then
    echo "    RESULT   : FAILED - one or more checks did not pass"
    echo "    ACTION   : Correct issues above and re-run this step"
    echo "  ========================================"
    echo ""
    for GID_VAL in $GID_FAILURES; do
        echo "    - GID $GID_VAL is already in use by another group"
    done
    echo ""
    for GID_VAL in $GID_FAILURES; do
        echo "RACF-WSGUEST-GID-IN-USE: GID $GID_VAL is already assigned."
    done
    echo "RACF-PREFLIGHT-FAILED: One or more pre-flight checks failed. See details above."
    exit 4
fi

echo "    RESULT        : ALL CLEAR — proceeding to WSGUEST creation"
echo "    WSGUEST Group : $WSGUEST_GRP (GID=$WSGUEST_GID) available"
echo "    WSGUEST User  : $WSGUEST_USR (UID=$WSGUEST_UID) available"
echo "  ========================================"

# ================================================================
# PART 2 — CREATE WSGUEST GROUP AND USER
# (only reached if ALL pre-flight checks passed)
# ================================================================
echo ""
echo "  ========================================"
echo "    Phase 1 WSGUEST: Creating Group and User"
echo "  ========================================"

CREATE_FAIL=0

# ----------------------------------------------------------------
# Step A: ADDGROUP for WSGUEST exclusive group
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Creating WSGUEST exclusive group"
echo "    Name       : $WSGUEST_GRP"
echo "    GID        : $WSGUEST_GID"
echo "    SuperGroup : $SUPGROUP"
echo "  ----------------------------------------"

OUTFILE="/tmp/wsg_grp_out_$$.txt"
if [ "$OMVS_MODE" = "AUTO" ]; then
    tsocmd "ADDGROUP $WSGUEST_GRP SUPGROUP($SUPGROUP) OMVS(AUTOGID)" > "$OUTFILE" 2>&1
else
    tsocmd "ADDGROUP $WSGUEST_GRP SUPGROUP($SUPGROUP) OMVS(GID($WSGUEST_GID))" > "$OUTFILE" 2>&1
fi
ADD_RC=$?
ADD_OUT=$(cat "$OUTFILE")
echo "$ADD_OUT"
rm -f "$OUTFILE"

if [ "$ADD_RC" = "0" ]; then
    echo "    ADDGROUP : OK (RC=0)"
    tsocmd "LISTGRP $WSGUEST_GRP OMVS"
    echo $? > "$RCFILE"
    LIST_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
    if [ "$LIST_RC" = "0" ]; then
        echo "    LISTGRP  : CONFIRMED - $WSGUEST_GRP exists with OMVS segment"
    else
        echo "    LISTGRP  : WARNING - ADDGROUP issued but verification failed (RC=$LIST_RC)"
        CREATE_FAIL=1
    fi
else
    echo "    ADDGROUP : FAILED (RC=$ADD_RC)"
    if [ "$OMVS_MODE" = "AUTO" ] && echo "$ADD_OUT" | grep -q "IRR52183I"; then
        echo "    CAUSE    : AUTOGID not available — SHARED.IDS profile missing or executor lacks READ access"
        echo "    FIX      : Run the following as a RACF SPECIAL user, then re-run this step:"
        echo "               RDEFINE FACILITY SHARED.IDS UACC(NONE)"
        echo "               PERMIT SHARED.IDS CLASS(FACILITY) ID(<executor-userid>) ACCESS(READ)"
        echo "               SETROPTS RACLIST(FACILITY) REFRESH"
        echo "    ALT FIX  : Set CYR_OMVS_MODE=MANUAL and provide explicit GID/UID values"
        echo ""
        echo "RACF-AUTOGID-NOT-AVAILABLE: SHARED.IDS not configured. See instructions above."
    else
        echo "    Action   : Investigate RACF error before proceeding"
    fi
    CREATE_FAIL=1
fi

# ----------------------------------------------------------------
# Step B: ADDUSER for WSGUEST unauthenticated user ID
# Only proceeds if ADDGROUP succeeded
# NOPASSWORD NOOIDCARD RESTRICTED - cannot log in interactively
# ----------------------------------------------------------------
if [ "$CREATE_FAIL" = "0" ]; then
    echo ""
    echo "  ----------------------------------------"
    echo "    Creating WSGUEST unauthenticated user ID"
    echo "    UserID  : $WSGUEST_USR"
    echo "    UID     : $WSGUEST_UID"
    echo "    DFLTGRP : $WSGUEST_GRP (exclusive - no other members)"
    echo "  ----------------------------------------"

    OUTFILE="/tmp/wsg_usr_out_$$.txt"
    if [ "$OMVS_MODE" = "AUTO" ]; then
        tsocmd "ADDUSER $WSGUEST_USR NAME('Liberty Unauthenticated User') DFLTGRP($WSGUEST_GRP) NOPASSWORD NOOIDCARD RESTRICTED OMVS(AUTOUID HOME('$HOME_PARENT/$WSGUEST_USR'))" > "$OUTFILE" 2>&1
    else
        tsocmd "ADDUSER $WSGUEST_USR NAME('Liberty Unauthenticated User') DFLTGRP($WSGUEST_GRP) NOPASSWORD NOOIDCARD RESTRICTED OMVS(UID($WSGUEST_UID) HOME('$HOME_PARENT/$WSGUEST_USR'))" > "$OUTFILE" 2>&1
    fi
    ADD_RC=$?
    ADD_OUT=$(cat "$OUTFILE")
    echo "$ADD_OUT"
    rm -f "$OUTFILE"

    if [ "$ADD_RC" = "0" ]; then
        echo "    ADDUSER  : OK (RC=0)"
        tsocmd "LISTUSER $WSGUEST_USR OMVS"
        echo $? > "$RCFILE"
        LIST_RC=$(cat "$RCFILE")
        rm -f "$RCFILE"
        if [ "$LIST_RC" = "0" ]; then
            echo "    LISTUSER : CONFIRMED - $WSGUEST_USR exists with OMVS segment"
        else
            echo "    LISTUSER : WARNING - ADDUSER issued but verification failed (RC=$LIST_RC)"
            CREATE_FAIL=1
        fi
    else
        echo "    ADDUSER  : FAILED (RC=$ADD_RC)"
        if [ "$OMVS_MODE" = "AUTO" ] && echo "$ADD_OUT" | grep -q "IRR52183I"; then
            echo "    CAUSE    : AUTOUID not available — SHARED.IDS profile missing or executor lacks READ access"
            echo "    FIX      : Run the following as a RACF SPECIAL user, then re-run this step:"
            echo "               RDEFINE FACILITY SHARED.IDS UACC(NONE)"
            echo "               PERMIT SHARED.IDS CLASS(FACILITY) ID(<executor-userid>) ACCESS(READ)"
            echo "               SETROPTS RACLIST(FACILITY) REFRESH"
            echo "    ALT FIX  : Set CYR_OMVS_MODE=MANUAL and provide explicit GID/UID values"
            echo ""
            echo "RACF-AUTOUID-NOT-AVAILABLE: SHARED.IDS not configured. See instructions above."
        else
            echo "    Action   : Investigate RACF error before proceeding"
        fi
        CREATE_FAIL=1
    fi
fi

# ----------------------------------------------------------------
# Final summary
# ----------------------------------------------------------------
echo ""
echo "  ========================================"
echo "    FINAL SUMMARY"
echo "  ========================================"

if [ "$CREATE_FAIL" = "1" ]; then
    echo "    RESULT : WSGUEST CREATION FAILED"
    echo "    ACTION : Review errors above"
    echo "  ========================================"
    echo ""
    echo "RACF-ADDUSER-FAILED: WSGUEST group or user creation failed. See output above."
    exit 8
fi

echo "    RESULT          : WSGUEST GROUP AND USER CREATED AND VERIFIED"
echo "    WSGUEST Group   : $WSGUEST_GRP (GID=$WSGUEST_GID) exclusive - no other members"
echo "    WSGUEST User    : $WSGUEST_USR NOPASSWORD NOOIDCARD RESTRICTED"
echo "    NOTE            : PERMIT $WSGUEST_USR to APPL in Phase 3 is MANDATORY"
echo "  ========================================"
echo ""
echo "Phase 1 WSGUEST complete. WSGUEST group and user created and verified."
exit 0
