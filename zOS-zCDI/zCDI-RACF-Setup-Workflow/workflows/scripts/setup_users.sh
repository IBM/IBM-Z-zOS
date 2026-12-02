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
# Phase 1c/1d: User Pre-flight Checks + ADDUSER (merged)
#
# CYR Liberty RACF Setup
#
# This script merges Phase 1c (check_users.sh) and Phase 1d (add_users.rexx)
# into a single z/OSMF step submitted as TSO-UNIX-shell.
#
# Flow:
#   Part 1: Run all pre-flight checks (same logic as check_users.sh)
#           If ANY check fails -> print RACF-PREFLIGHT-FAILED and exit 4
#   Part 2: Only reached if ALL checks pass
#           ADDUSER Angel and Liberty users then verifies each
#
# Variables consumed:
#   CYR_OMVS_MODE      - AUTO (use AUTOUID) or MANUAL (use explicit UIDs)
#   CYR_ANGEL_GROUP    - Angel RACF group (DFLTGRP, locked from Phase 1a)
#   CYR_LIBERTY_GROUP  - Liberty RACF group (DFLTGRP, locked from Phase 1a)
#   CYR_ANGEL_USERID   - Angel user ID to create (must not exist)
#   CYR_ANGEL_UID      - Angel OMVS UID (MANUAL mode only, must be free)
#   CYR_LIBERTY_USERID - Liberty user ID to create (must not exist)
#   CYR_LIBERTY_UID    - Liberty OMVS UID (MANUAL mode only, must be free)
#
# successPattern = "Phase 1 Users complete"
# failedPattern  = "RACF-GROUP-NOT-FOUND"
#                  "RACF-UID-IN-USE"
#                  "RACF-USERID-EXISTS"
#                  "RACF-ADDUSER-FAILED"
#                  "RACF-ERROR"
#                  "RACF-PREFLIGHT-FAILED"
#--------------------------------------------------------------------

OMVS_MODE="${instance-CYR_OMVS_MODE}"
HOME_PARENT="${instance-CYR_HOME_PARENT_DIR}"
ANGEL_GROUP="${instance-CYR_ANGEL_GROUP}"
LIBERTY_GROUP="${instance-CYR_LIBERTY_GROUP}"
ANGEL_USER="${instance-CYR_ANGEL_USERID}"
ANGEL_UID="${instance-CYR_ANGEL_UID}"
LIBERTY_USER="${instance-CYR_LIBERTY_USERID}"
LIBERTY_UID="${instance-CYR_LIBERTY_UID}"

RCFILE="/tmp/setupusr_rc_$$.txt"
FAIL=0
GRP_FAILURES=""
UID_FAILURES=""
USR_FAILURES=""

echo "  ========================================"
echo "    Phase 1 Users: Pre-flight + Creation"
echo "  ========================================"
echo "    OMVS Mode     : $OMVS_MODE"
echo "    Angel  Group  : $ANGEL_GROUP  (DFLTGRP - locked from Phase 1a)"
echo "    Liberty Group : $LIBERTY_GROUP  (DFLTGRP - locked from Phase 1a)"
if [ "$OMVS_MODE" = "MANUAL" ]; then
echo "    Angel  User   : $ANGEL_USER   UID=$ANGEL_UID"
echo "    Liberty User  : $LIBERTY_USER   UID=$LIBERTY_UID"
else
echo "    Angel  User   : $ANGEL_USER   UID=AUTO"
echo "    Liberty User  : $LIBERTY_USER   UID=AUTO"
fi
echo "  ========================================"

# ================================================================
# PART 1 — PRE-FLIGHT CHECKS
# ================================================================

# ----------------------------------------------------------------
# Check 0: Duplicate input validation - no RACF calls needed
# Both user IDs must be unique, both UIDs must be unique
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 0] Duplicate input validation"
echo "  ----------------------------------------"

DUP_FAIL=0

# MANUAL mode: both UID values must be provided
if [ "$OMVS_MODE" = "MANUAL" ]; then
    MISSING_UIDS=""
    [ -z "$ANGEL_UID"   ] && MISSING_UIDS="$MISSING_UIDS CYR_ANGEL_UID"
    [ -z "$LIBERTY_UID" ] && MISSING_UIDS="$MISSING_UIDS CYR_LIBERTY_UID"
    if [ -n "$MISSING_UIDS" ]; then
        echo "    MISSING UID(s) : CYR_OMVS_MODE=MANUAL but these are empty:$MISSING_UIDS"
        echo "    ACTION         : Provide both UID values when using MANUAL mode"
        echo ""
        echo "RACF-PREFLIGHT-FAILED: MANUAL mode requires all UID values. Correct inputs and retry."
        rm -f "$RCFILE"
        exit 4
    fi
    echo "    Both UIDs provided : OK (MANUAL mode)"
fi

if [ "$ANGEL_USER" = "$LIBERTY_USER" ]; then
    echo "    DUPLICATE USERID : CYR_ANGEL_USERID and CYR_LIBERTY_USERID both = $ANGEL_USER"
    DUP_FAIL=1
fi

if [ "$OMVS_MODE" = "MANUAL" ] && [ "$ANGEL_UID" = "$LIBERTY_UID" ]; then
    echo "    DUPLICATE UID    : CYR_ANGEL_UID and CYR_LIBERTY_UID both = $ANGEL_UID"
    DUP_FAIL=1
fi

if [ "$DUP_FAIL" = "1" ]; then
    echo ""
    echo "  RESULT   : FAILED - duplicate values in input"
    echo "  ACTION   : Both user IDs must be unique"
    [ "$OMVS_MODE" = "MANUAL" ] && echo "  ACTION   : Both UIDs must also be unique"
    echo ""
    echo "RACF-PREFLIGHT-FAILED: Duplicate user IDs or UIDs supplied. Correct inputs and retry."
    rm -f "$RCFILE"
    exit 4
fi

echo "    Both user IDs unique : OK"
[ "$OMVS_MODE" = "MANUAL" ] && echo "    Both UIDs unique     : OK"
[ "$OMVS_MODE" = "AUTO"   ] && echo "    UID check skipped    : AUTO mode — RACF assigns UIDs"

# ----------------------------------------------------------------
# Check 1: Both DFLTGRP groups must EXIST in RACF
# These were created in Phase 1a - if missing something is wrong
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 1] DFLTGRP group availability"
echo "  ----------------------------------------"

for PAIR in "$ANGEL_GROUP:Angel Group(CYR_ANGEL_GROUP)" \
            "$LIBERTY_GROUP:Liberty Group(CYR_LIBERTY_GROUP)"; do
    GRP_VAL=$(echo "$PAIR" | cut -d: -f1)
    GRP_LBL=$(echo "$PAIR" | cut -d: -f2)

    tsocmd "LISTGRP $GRP_VAL OMVS"
    echo $? > "$RCFILE"
    GRP_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$GRP_RC" = "0" ]; then
        echo "    $GRP_LBL ($GRP_VAL) : OK - exists in RACF"
    elif [ "$GRP_RC" = "4" ]; then
        echo "    $GRP_LBL ($GRP_VAL) : FAILED - group not found"
        echo "    NOTE : This group should have been created in Phase 1a"
        GRP_FAILURES="$GRP_FAILURES $GRP_VAL"
        FAIL=1
    else
        echo "    $GRP_LBL ($GRP_VAL) : RACF ERROR (RC=$GRP_RC)"
        GRP_FAILURES="$GRP_FAILURES $GRP_VAL"
        FAIL=1
    fi
done

# ----------------------------------------------------------------
# Check 2: Both UIDs must be FREE
# One LISTUSER * OMVS scan - check both UIDs
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 2] UID availability"
echo "  ----------------------------------------"

if [ "$OMVS_MODE" = "AUTO" ]; then
    echo "    Skipped — AUTO mode, RACF assigns UIDs via AUTOUID"
else
    ALL_OMVS=$(tsocmd "LISTUSER * OMVS" 2>/dev/null)

    for PAIR in "$ANGEL_UID:ANGEL_UID(CYR_ANGEL_UID)" \
                "$LIBERTY_UID:LIBERTY_UID(CYR_LIBERTY_UID)"; do
        UID_VAL=$(echo "$PAIR" | cut -d: -f1)
        UID_LBL=$(echo "$PAIR" | cut -d: -f2)
        PADDED=$(printf "%010d" "$UID_VAL")
        MATCH=$(echo "$ALL_OMVS" | grep "UID= $PADDED")
        if [ -n "$MATCH" ]; then
            echo "    $UID_LBL = $UID_VAL : IN USE - already assigned"
            UID_FAILURES="$UID_FAILURES $UID_VAL"
            FAIL=1
        else
            echo "    $UID_LBL = $UID_VAL : OK - available"
        fi
    done
fi

# ----------------------------------------------------------------
# Check 3: Both user IDs must be ABSENT in RACF
# LISTUSER RC=0 = exists = block
# LISTUSER RC=4 = not found = safe to create
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 3] User ID availability"
echo "  ----------------------------------------"

for PAIR in "$ANGEL_USER:Angel User(CYR_ANGEL_USERID)" \
            "$LIBERTY_USER:Liberty User(CYR_LIBERTY_USERID)"; do
    USR_VAL=$(echo "$PAIR" | cut -d: -f1)
    USR_LBL=$(echo "$PAIR" | cut -d: -f2)

    tsocmd "LISTUSER $USR_VAL"
    echo $? > "$RCFILE"
    USR_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$USR_RC" = "0" ]; then
        echo "    $USR_LBL ($USR_VAL) : EXISTS - already in RACF"
        USR_FAILURES="$USR_FAILURES $USR_VAL"
        FAIL=1
    elif [ "$USR_RC" = "4" ]; then
        echo "    $USR_LBL ($USR_VAL) : OK - available"
    else
        echo "    $USR_LBL ($USR_VAL) : RACF ERROR (RC=$USR_RC)"
        USR_FAILURES="$USR_FAILURES $USR_VAL"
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
    echo "  ========================================"
    echo ""
    for GRP_VAL in $GRP_FAILURES; do
        echo "    - Group $GRP_VAL not found in RACF (must exist from Phase 1a)"
    done
    for UID_VAL in $UID_FAILURES; do
        echo "    - UID $UID_VAL is already in use"
    done
    for USR_VAL in $USR_FAILURES; do
        echo "    - User ID $USR_VAL already exists in RACF"
    done
    echo ""
    for GRP_VAL in $GRP_FAILURES; do
        echo "RACF-GROUP-NOT-FOUND: $GRP_VAL does not exist in RACF."
    done
    for UID_VAL in $UID_FAILURES; do
        echo "RACF-UID-IN-USE: UID $UID_VAL is already assigned to another user."
    done
    for USR_VAL in $USR_FAILURES; do
        echo "RACF-USERID-EXISTS: $USR_VAL already exists in RACF."
    done
    echo "RACF-PREFLIGHT-FAILED: One or more pre-flight checks failed. See details above."
    exit 4
fi

echo "    RESULT        : ALL CLEAR — proceeding to user creation"
echo "    Angel  Group  : $ANGEL_GROUP exists (DFLTGRP ready)"
echo "    Liberty Group : $LIBERTY_GROUP exists (DFLTGRP ready)"
if [ "$OMVS_MODE" = "MANUAL" ]; then
echo "    Angel  UID    : $ANGEL_UID available"
echo "    Liberty UID   : $LIBERTY_UID available"
else
echo "    Angel  UID    : AUTO (RACF assigns)"
echo "    Liberty UID   : AUTO (RACF assigns)"
fi
echo "    Angel  User   : $ANGEL_USER available"
echo "    Liberty User  : $LIBERTY_USER available"
echo "  ========================================"

# ================================================================
# PART 2 — ADDUSER (only reached if ALL pre-flight checks passed)
# ================================================================
echo ""
echo "  ========================================"
echo "    Phase 1 Users: Creating RACF User IDs"
echo "  ========================================"

CREATE_FAIL=0

for PAIR in "$ANGEL_USER:$ANGEL_UID:$ANGEL_GROUP:Angel Process User" \
            "$LIBERTY_USER:$LIBERTY_UID:$LIBERTY_GROUP:Liberty Server User"; do
    USR_VAL=$(echo "$PAIR" | cut -d: -f1)
    UID_VAL=$(echo "$PAIR" | cut -d: -f2)
    GRP_VAL=$(echo "$PAIR" | cut -d: -f3)
    USR_LBL=$(echo "$PAIR" | cut -d: -f4-)

    echo ""
    echo "  ----------------------------------------"
    echo "    Creating: $USR_LBL"
    echo "    UserID  : $USR_VAL"
    echo "    UID     : $UID_VAL"
    echo "    DFLTGRP : $GRP_VAL"
    echo "  ----------------------------------------"

    OUTFILE="/tmp/usr_out_$$.txt"
    if [ "$OMVS_MODE" = "AUTO" ]; then
        tsocmd "ADDUSER $USR_VAL NAME('CYR Liberty STC') DFLTGRP($GRP_VAL) NOPASSWORD OMVS(AUTOUID HOME('$HOME_PARENT/$USR_VAL'))" > "$OUTFILE" 2>&1
    else
        tsocmd "ADDUSER $USR_VAL NAME('CYR Liberty STC') DFLTGRP($GRP_VAL) NOPASSWORD OMVS(UID($UID_VAL) HOME('$HOME_PARENT/$USR_VAL'))" > "$OUTFILE" 2>&1
    fi
    ADD_RC=$?
    ADD_OUT=$(cat "$OUTFILE")
    echo "$ADD_OUT"
    rm -f "$OUTFILE"

    if [ "$ADD_RC" = "0" ]; then
        echo "    ADDUSER  : OK (RC=0)"
        tsocmd "LISTUSER $USR_VAL OMVS"
        echo $? > "$RCFILE"
        LIST_RC=$(cat "$RCFILE")
        rm -f "$RCFILE"
        if [ "$LIST_RC" = "0" ]; then
            echo "    LISTUSER : CONFIRMED - $USR_VAL exists in RACF with OMVS segment"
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
            echo "    ALT FIX  : Set CYR_OMVS_MODE=MANUAL and provide explicit UID values"
            echo ""
            echo "RACF-AUTOUID-NOT-AVAILABLE: SHARED.IDS not configured. See instructions above."
        else
            echo "    Action   : Investigate RACF error before proceeding"
        fi
        CREATE_FAIL=1
    fi
done

# ----------------------------------------------------------------
# Final summary
# ----------------------------------------------------------------
echo ""
echo "  ========================================"
echo "    FINAL SUMMARY"
echo "  ========================================"

if [ "$CREATE_FAIL" = "1" ]; then
    echo "    RESULT : ONE OR MORE USERS FAILED TO CREATE"
    echo "    ACTION : Review errors above"
    echo "  ========================================"
    echo ""
    echo "RACF-ADDUSER-FAILED: One or more ADDUSER commands failed. See output above."
    exit 8
fi

echo "    RESULT        : ALL USERS CREATED AND VERIFIED"
echo "    Angel  User   : $ANGEL_USER (UID=$ANGEL_UID) DFLTGRP=$ANGEL_GROUP NOPASSWORD"
echo "    Liberty User  : $LIBERTY_USER (UID=$LIBERTY_UID) DFLTGRP=$LIBERTY_GROUP NOPASSWORD"
echo "    Both users are NOPASSWORD - cannot log in interactively"
echo "    Next          : Phase 1 WSGUEST ready to run"
echo "  ========================================"
echo ""
echo "Phase 1 Users complete. Both RACF user IDs created and verified."
exit 0
