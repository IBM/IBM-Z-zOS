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
# Phase 1: Groups — Pre-flight Check + ADDGROUP (merged)
#
# CYR Liberty RACF Setup
#
# This script merges Phase 1a (check_group.sh) and Phase 1b (add_group.rexx)
# into a single z/OSMF step submitted as TSO-UNIX-shell.
#
# Flow:
#   Part 1: Run all pre-flight checks (same logic as check_group.sh)
#           If ANY check fails → print RACF-PREFLIGHT-FAILED and exit 4
#   Part 2: Only reached if ALL checks pass
#           Calls tsocmd ADDGROUP for all 4 groups then verifies each
#
# Variables consumed:
#   CYR_OMVS_MODE     - AUTO (use AUTOGID) or MANUAL (use explicit GIDs)
#   CYR_SUPGROUP      - superior group (must exist)
#   CYR_ANGEL_GROUP   - Angel process RACF group (must not exist)
#   CYR_ANGEL_GID     - Angel group OMVS GID (MANUAL mode only, must be free)
#   CYR_LIBERTY_GROUP - Liberty server RACF group (must not exist)
#   CYR_LIBERTY_GID   - Liberty group OMVS GID (MANUAL mode only, must be free)
#   CYR_ADMIN_GROUP   - Application admin RACF group (must not exist)
#   CYR_ADMIN_GID     - Admin group OMVS GID (MANUAL mode only, must be free)
#   CYR_USER_GROUP    - Application user RACF group (must not exist)
#   CYR_USER_GID      - User group OMVS GID (MANUAL mode only, must be free)
#
# successPattern = "Phase 1 Groups complete"
# failedPattern  = "RACF-SUPGROUP-NOT-FOUND"
#                  "RACF-GID-IN-USE"
#                  "RACF-GROUP-EXISTS"
#                  "RACF-ADDGROUP-FAILED"
#                  "RACF-ERROR"
#                  "RACF-PREFLIGHT-FAILED"
#--------------------------------------------------------------------

OMVS_MODE="${instance-CYR_OMVS_MODE}"
SUPGROUP="${instance-CYR_SUPGROUP}"
ANGEL_GRP="${instance-CYR_ANGEL_GROUP}"
ANGEL_GID="${instance-CYR_ANGEL_GID}"
LIBERTY_GRP="${instance-CYR_LIBERTY_GROUP}"
LIBERTY_GID="${instance-CYR_LIBERTY_GID}"
ADMIN_GRP="${instance-CYR_ADMIN_GROUP}"
ADMIN_GID="${instance-CYR_ADMIN_GID}"
USER_GRP="${instance-CYR_USER_GROUP}"
USER_GID="${instance-CYR_USER_GID}"

RCFILE="/tmp/grp_rc_$$.txt"
FAIL=0
SUP_FAILURES=""
GID_FAILURES=""
GRP_FAILURES=""

echo "  ========================================"
echo "    Phase 1 Groups: Pre-flight + Creation"
echo "  ========================================"
echo "    OMVS Mode       : $OMVS_MODE"
echo "    Superior Group  : $SUPGROUP"
if [ "$OMVS_MODE" = "MANUAL" ]; then
echo "    Angel Group     : $ANGEL_GRP   GID=$ANGEL_GID"
echo "    Liberty Group   : $LIBERTY_GRP   GID=$LIBERTY_GID"
echo "    Admin Group     : $ADMIN_GRP   GID=$ADMIN_GID"
echo "    User Group      : $USER_GRP   GID=$USER_GID"
else
echo "    Angel Group     : $ANGEL_GRP   GID=AUTO"
echo "    Liberty Group   : $LIBERTY_GRP   GID=AUTO"
echo "    Admin Group     : $ADMIN_GRP   GID=AUTO"
echo "    User Group      : $USER_GRP   GID=AUTO"
fi
echo "  ========================================"

# ================================================================
# PART 1 — PRE-FLIGHT CHECKS
# ================================================================

# ----------------------------------------------------------------
# Check 0: Duplicate input validation — no RACF calls
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 0] Duplicate input validation"
echo "  ----------------------------------------"

DUP_FAIL=0

# MANUAL mode: all 4 GID values must be provided
if [ "$OMVS_MODE" = "MANUAL" ]; then
    MISSING_GIDS=""
    [ -z "$ANGEL_GID"   ] && MISSING_GIDS="$MISSING_GIDS CYR_ANGEL_GID"
    [ -z "$LIBERTY_GID" ] && MISSING_GIDS="$MISSING_GIDS CYR_LIBERTY_GID"
    [ -z "$ADMIN_GID"   ] && MISSING_GIDS="$MISSING_GIDS CYR_ADMIN_GID"
    [ -z "$USER_GID"    ] && MISSING_GIDS="$MISSING_GIDS CYR_USER_GID"
    if [ -n "$MISSING_GIDS" ]; then
        echo "    MISSING GID(s) : CYR_OMVS_MODE=MANUAL but these are empty:$MISSING_GIDS"
        echo "    ACTION         : Provide all 4 GID values when using MANUAL mode"
        echo ""
        echo "RACF-PREFLIGHT-FAILED: MANUAL mode requires all GID values. Correct inputs and retry."
        rm -f "$RCFILE"
        exit 4
    fi
    echo "    All 4 GIDs provided : OK (MANUAL mode)"
fi

for A_VAL in "$ANGEL_GRP:ANGEL_GROUP" "$LIBERTY_GRP:LIBERTY_GROUP" \
             "$ADMIN_GRP:ADMIN_GROUP" "$USER_GRP:USER_GROUP"; do
    A_NAME=$(echo "$A_VAL" | cut -d: -f1)
    A_LBL=$(echo "$A_VAL"  | cut -d: -f2)
    for B_VAL in "$ANGEL_GRP:ANGEL_GROUP" "$LIBERTY_GRP:LIBERTY_GROUP" \
                 "$ADMIN_GRP:ADMIN_GROUP" "$USER_GRP:USER_GROUP"; do
        B_NAME=$(echo "$B_VAL" | cut -d: -f1)
        B_LBL=$(echo "$B_VAL"  | cut -d: -f2)
        if [ "$A_LBL" != "$B_LBL" ] && [ "$A_NAME" = "$B_NAME" ]; then
            echo "    DUPLICATE GROUP  : $A_LBL and $B_LBL both = $A_NAME"
            DUP_FAIL=1
        fi
    done
done

if [ "$OMVS_MODE" = "MANUAL" ]; then
    for A_VAL in "$ANGEL_GID:ANGEL_GID" "$LIBERTY_GID:LIBERTY_GID" \
                 "$ADMIN_GID:ADMIN_GID" "$USER_GID:USER_GID"; do
        A_NUM=$(echo "$A_VAL" | cut -d: -f1)
        A_LBL=$(echo "$A_VAL" | cut -d: -f2)
        for B_VAL in "$ANGEL_GID:ANGEL_GID" "$LIBERTY_GID:LIBERTY_GID" \
                     "$ADMIN_GID:ADMIN_GID" "$USER_GID:USER_GID"; do
            B_NUM=$(echo "$B_VAL" | cut -d: -f1)
            B_LBL=$(echo "$B_VAL" | cut -d: -f2)
            if [ "$A_LBL" != "$B_LBL" ] && [ "$A_NUM" = "$B_NUM" ]; then
                echo "    DUPLICATE GID    : $A_LBL and $B_LBL both = $A_NUM"
                DUP_FAIL=1
            fi
        done
    done
fi

if [ "$DUP_FAIL" = "1" ]; then
    echo ""
    echo "  RESULT   : FAILED - duplicate values in input"
    echo "  ACTION   : All 4 group names must be unique"
    [ "$OMVS_MODE" = "MANUAL" ] && echo "  ACTION   : All 4 GIDs must also be unique"
    echo ""
    echo "RACF-PREFLIGHT-FAILED: Duplicate group names or GIDs supplied. Correct inputs and retry."
    rm -f "$RCFILE"
    exit 4
fi

echo "    All group names unique : OK"
[ "$OMVS_MODE" = "MANUAL" ] && echo "    All GIDs unique        : OK"
[ "$OMVS_MODE" = "AUTO"   ] && echo "    GID check skipped      : AUTO mode — RACF assigns GIDs"

# ----------------------------------------------------------------
# Check 1: Superior group must exist in RACF
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 1] Superior group availability"
echo "  ----------------------------------------"

tsocmd "LISTGRP $SUPGROUP OMVS"
echo $? > "$RCFILE"
SUP_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$SUP_RC" = "0" ]; then
    echo "    SUPGROUP $SUPGROUP : OK - exists in RACF"
else
    echo "    SUPGROUP $SUPGROUP : FAILED - not found in RACF"
    SUP_FAILURES="$SUPGROUP"
    FAIL=1
fi

# ----------------------------------------------------------------
# Check 2: GID availability (MANUAL mode only)
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 2] GID availability"
echo "  ----------------------------------------"

if [ "$OMVS_MODE" = "AUTO" ]; then
    echo "    Skipped — AUTO mode, RACF assigns GIDs via AUTOGID"
else
    ALL_OMVS=$(tsocmd "LISTGRP * OMVS" 2>/dev/null)

    for PAIR in "$ANGEL_GID:ANGEL_GID(CYR_ANGEL_GID)" \
                "$LIBERTY_GID:LIBERTY_GID(CYR_LIBERTY_GID)" \
                "$ADMIN_GID:ADMIN_GID(CYR_ADMIN_GID)" \
                "$USER_GID:USER_GID(CYR_USER_GID)"; do
        GID_VAL=$(echo "$PAIR" | cut -d: -f1)
        GID_LBL=$(echo "$PAIR" | cut -d: -f2)
        PADDED=$(printf "%010d" "$GID_VAL")
        MATCH=$(echo "$ALL_OMVS" | grep "GID= $PADDED")
        if [ -n "$MATCH" ]; then
            echo "    $GID_LBL = $GID_VAL : IN USE"
            GID_FAILURES="$GID_FAILURES $GID_VAL"
            FAIL=1
        else
            echo "    $GID_LBL = $GID_VAL : OK - available"
        fi
    done
fi

# ----------------------------------------------------------------
# Check 3: All 4 Liberty group names must be ABSENT in RACF
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 3] Group name availability"
echo "  ----------------------------------------"

for PAIR in "$ANGEL_GRP:Angel Group(CYR_ANGEL_GROUP)" \
            "$LIBERTY_GRP:Liberty Group(CYR_LIBERTY_GROUP)" \
            "$ADMIN_GRP:Admin Group(CYR_ADMIN_GROUP)" \
            "$USER_GRP:User Group(CYR_USER_GROUP)"; do
    GRP_VAL=$(echo "$PAIR" | cut -d: -f1)
    GRP_LBL=$(echo "$PAIR" | cut -d: -f2)

    tsocmd "LISTGRP $GRP_VAL OMVS"
    echo $? > "$RCFILE"
    GRP_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$GRP_RC" = "0" ]; then
        echo "    $GRP_LBL ($GRP_VAL) : EXISTS - already in RACF"
        GRP_FAILURES="$GRP_FAILURES $GRP_VAL"
        FAIL=1
    elif [ "$GRP_RC" = "4" ]; then
        echo "    $GRP_LBL ($GRP_VAL) : OK - available"
    else
        echo "    $GRP_LBL ($GRP_VAL) : RACF ERROR (RC=$GRP_RC)"
        GRP_FAILURES="$GRP_FAILURES $GRP_VAL"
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
    echo "    RESULT : FAILED - one or more checks did not pass"
    echo "    ACTION : Correct issues below and re-run this step"
    echo "  ========================================"
    echo ""
    if [ -n "$SUP_FAILURES" ]; then
        echo "    - Superior group $SUP_FAILURES not found in RACF"
    fi
    for GID_VAL in $GID_FAILURES; do
        echo "    - GID $GID_VAL is already in use"
    done
    for GRP_VAL in $GRP_FAILURES; do
        echo "    - Group $GRP_VAL already exists in RACF"
    done
    echo ""
    if [ -n "$SUP_FAILURES" ]; then
        echo "RACF-SUPGROUP-NOT-FOUND: $SUP_FAILURES does not exist in RACF."
    fi
    for GID_VAL in $GID_FAILURES; do
        echo "RACF-GID-IN-USE: GID $GID_VAL is already assigned to another group."
    done
    for GRP_VAL in $GRP_FAILURES; do
        echo "RACF-GROUP-EXISTS: $GRP_VAL already exists in RACF."
    done
    echo "RACF-PREFLIGHT-FAILED: One or more pre-flight checks failed. See details above."
    exit 4
fi

echo "    RESULT      : ALL CLEAR — proceeding to group creation"
echo "    SUPGROUP    : $SUPGROUP exists"
echo "    Angel Group : $ANGEL_GRP (GID=$ANGEL_GID) available"
echo "    Liberty Grp : $LIBERTY_GRP (GID=$LIBERTY_GID) available"
echo "    Admin Group : $ADMIN_GRP (GID=$ADMIN_GID) available"
echo "    User Group  : $USER_GRP (GID=$USER_GID) available"
echo "  ========================================"

# ================================================================
# PART 2 — ADDGROUP (only reached if ALL pre-flight checks passed)
# ================================================================
echo ""
echo "  ========================================"
echo "    Phase 1 Groups: Creating RACF Groups"
echo "  ========================================"

CREATE_FAIL=0

for PAIR in "$ANGEL_GRP:$ANGEL_GID:Angel Process Group" \
            "$LIBERTY_GRP:$LIBERTY_GID:Liberty Server Group" \
            "$ADMIN_GRP:$ADMIN_GID:Application Admin Group" \
            "$USER_GRP:$USER_GID:Application User Group"; do
    GRP_VAL=$(echo "$PAIR" | cut -d: -f1)
    GID_VAL=$(echo "$PAIR" | cut -d: -f2)
    GRP_LBL=$(echo "$PAIR" | cut -d: -f3-)

    echo ""
    echo "  ----------------------------------------"
    echo "    Creating: $GRP_LBL"
    echo "    Name   : $GRP_VAL"
    if [ "$OMVS_MODE" = "AUTO" ]; then
    echo "    GID    : AUTO (RACF assigns)"
    else
    echo "    GID    : $GID_VAL"
    fi
    echo "    SUPGRP : $SUPGROUP"
    echo "  ----------------------------------------"

    OUTFILE="/tmp/grp_out_$$.txt"
    if [ "$OMVS_MODE" = "AUTO" ]; then
        tsocmd "ADDGROUP $GRP_VAL SUPGROUP($SUPGROUP) OMVS(AUTOGID)" > "$OUTFILE" 2>&1
    else
        tsocmd "ADDGROUP $GRP_VAL SUPGROUP($SUPGROUP) OMVS(GID($GID_VAL))" > "$OUTFILE" 2>&1
    fi
    ADD_RC=$?
    ADD_OUT=$(cat "$OUTFILE")
    echo "$ADD_OUT"
    rm -f "$OUTFILE"

    if [ "$ADD_RC" = "0" ]; then
        echo "    ADDGROUP : OK (RC=0)"
        tsocmd "LISTGRP $GRP_VAL OMVS"
        echo $? > "$RCFILE"
        LIST_RC=$(cat "$RCFILE")
        rm -f "$RCFILE"
        if [ "$LIST_RC" = "0" ]; then
            echo "    LISTGRP  : CONFIRMED - $GRP_VAL exists with OMVS segment"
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
            echo "    ALT FIX  : Set CYR_OMVS_MODE=MANUAL and provide explicit GID values"
            echo ""
            echo "RACF-AUTOGID-NOT-AVAILABLE: SHARED.IDS not configured. See instructions above."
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
    echo "    RESULT : ONE OR MORE GROUPS FAILED TO CREATE"
    echo "    ACTION : Review errors above"
    echo "  ========================================"
    echo ""
    echo "RACF-ADDGROUP-FAILED: One or more ADDGROUP commands failed. See output above."
    exit 8
fi

echo "    RESULT      : ALL GROUPS CREATED AND VERIFIED"
echo "    Angel Grp   : $ANGEL_GRP (GID=$ANGEL_GID)"
echo "    Liberty Grp : $LIBERTY_GRP (GID=$LIBERTY_GID)"
echo "    Admin Grp   : $ADMIN_GRP (GID=$ADMIN_GID)"
echo "    User Grp    : $USER_GRP (GID=$USER_GID)"
echo "    Next        : Phase 1 Users ready to run"
echo "  ========================================"
echo ""
echo "Phase 1 Groups complete. All 4 RACF groups created and verified."
exit 0
