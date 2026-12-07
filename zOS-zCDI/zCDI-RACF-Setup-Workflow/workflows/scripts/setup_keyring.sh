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
# Phase 4c/4d: Keyring Pre-flight Checks + Keyring Creation (merged)
#
# CYR Liberty RACF Setup
#
# This script merges Phase 4c (check_keyring.sh) and Phase 4d (add_keyring.rexx)
# into a single z/OSMF step submitted as TSO-UNIX-shell.
#
# Flow:
#   Part 1: Run all pre-flight checks (same logic as check_keyring.sh)
#           If ANY check fails -> print RACF-PREFLIGHT-FAILED and exit 4
#   Part 2: Only reached if ALL checks pass
#           SETROPTS CLASSACT(DIGTRING)
#           RACDCERT ADDRING
#           RACDCERT CONNECT CA USAGE(CERTAUTH)
#           RDEFINE RDATALIB + PERMIT Liberty user
#           PERMIT IRR.DIGTCERT.LISTRING CLASS(FACILITY)
#           SETROPTS RACLIST(RDATALIB FACILITY DIGTRING) REFRESH
#
# Variables consumed:
#   CYR_LIBERTY_USERID - Liberty server user ID
#   CYR_KEYRING        - Keyring name
#   CYR_CA_LABEL       - CA label in CERTAUTH
#
# successPattern = "Phase 4 Keyring complete"
# failedPattern  = "RACF-USER-MISSING"
#                  "RACF-CA-NOT-FOUND"
#                  "RACF-RING-ALREADY-EXISTS"
#                  "RACF-ADDRING-FAILED"
#                  "RACF-PREFLIGHT-FAILED"
#--------------------------------------------------------------------

LIBERTY_USER="${instance-CYR_LIBERTY_USERID}"
KEYRING="${instance-CYR_KEYRING}"
CA_LBL="${instance-CYR_CA_LABEL}"

RCFILE="/tmp/setupring_rc_$$.txt"
FAIL=0
MISSING_USER=""
MISSING_CA=""
RING_CONFLICT=""

echo "  ========================================"
echo "    Phase 4 Keyring: Pre-flight + Creation"
echo "  ========================================"
echo "    Liberty User   : $LIBERTY_USER"
echo "    Keyring Name   : $KEYRING"
echo "    CA Label       : $CA_LBL"
echo "  ========================================"

# ================================================================
# PART 1 — PRE-FLIGHT CHECKS
# ================================================================

# ----------------------------------------------------------------
# Check 1: Liberty User must exist
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 1] Liberty User must exist"
echo "  ----------------------------------------"

tsocmd "LISTUSER $LIBERTY_USER"
echo $? > "$RCFILE"
USR_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$USR_RC" = "0" ]; then
    echo "    $LIBERTY_USER : EXISTS - OK"
elif [ "$USR_RC" = "4" ]; then
    echo "    $LIBERTY_USER : MISSING - FAIL"
    echo "    Liberty user ID must exist before keyring creation."
    MISSING_USER="$LIBERTY_USER"
    FAIL=1
else
    echo "    $LIBERTY_USER : RACF ERROR (RC=$USR_RC)"
    MISSING_USER="$LIBERTY_USER"
    FAIL=1
fi

# ----------------------------------------------------------------
# Check 2: CA Certificate must exist in CERTAUTH
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 2] CA Certificate in CERTAUTH"
echo "  ----------------------------------------"

tsocmd "RACDCERT CERTAUTH LIST(LABEL('$CA_LBL'))"
echo $? > "$RCFILE"
CA_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$CA_RC" = "0" ]; then
    echo "    CERTAUTH('$CA_LBL') : EXISTS - OK"
elif [ "$CA_RC" = "4" ]; then
    echo "    CERTAUTH('$CA_LBL') : NOT FOUND - FAIL"
    echo "    CA certificate must exist to be connected into keyring."
    MISSING_CA="$CA_LBL"
    FAIL=1
else
    echo "    CERTAUTH('$CA_LBL') : RACF ERROR (RC=$CA_RC)"
    MISSING_CA="$CA_LBL"
    FAIL=1
fi

# ----------------------------------------------------------------
# Check 3: Keyring must NOT already exist
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 3] Keyring for Liberty user (must be absent)"
echo "  ----------------------------------------"

tsocmd "RACDCERT LISTRING($KEYRING) ID($LIBERTY_USER)"
echo $? > "$RCFILE"
RING_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$RING_RC" = "4" ]; then
    echo "    Ring $KEYRING ID($LIBERTY_USER) : absent - OK, will be created"
elif [ "$RING_RC" = "0" ]; then
    echo "    Ring $KEYRING ID($LIBERTY_USER) : ALREADY EXISTS - FAIL"
    echo "    Keyring already exists for user $LIBERTY_USER."
    RING_CONFLICT="$KEYRING"
    FAIL=1
else
    echo "    Ring $KEYRING ID($LIBERTY_USER) : RACF ERROR (RC=$RING_RC)"
    RING_CONFLICT="$KEYRING"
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
    echo "    RESULT   : FAILED - pre-flight checks did not pass"
    echo "    ACTION   : Correct issues below and re-run this step"
    echo "  ========================================"
    echo ""
    if [ -n "$MISSING_USER" ]; then
        echo "RACF-USER-MISSING: Liberty user ID '$MISSING_USER' not found in RACF."
    fi
    if [ -n "$MISSING_CA" ]; then
        echo "RACF-CA-NOT-FOUND: CA certificate '$MISSING_CA' not found in CERTAUTH."
    fi
    if [ -n "$RING_CONFLICT" ]; then
        echo "RACF-RING-ALREADY-EXISTS: Keyring '$RING_CONFLICT' already exists for user '$LIBERTY_USER'."
    fi
    echo "RACF-PREFLIGHT-FAILED: One or more pre-flight checks failed. See details above."
    exit 4
fi

echo "    RESULT         : ALL CLEAR — proceeding to keyring creation"
echo "    Liberty User   : present"
echo "    CA Certificate : present"
echo "    Keyring        : absent - will be created"
echo "  ========================================"

# ================================================================
# PART 2 — CREATE KEYRING
# (only reached if ALL pre-flight checks passed)
# ================================================================
echo ""
echo "  ========================================"
echo "    Phase 4 Keyring: Creating Keyring and Authorizing"
echo "  ========================================"

CREATE_FAIL=0

# ----------------------------------------------------------------
# SETROPTS CLASSACT(DIGTRING)
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step A: SETROPTS CLASSACT(DIGTRING)"
echo "  ----------------------------------------"

tsocmd "SETROPTS CLASSACT(DIGTRING)"
echo $? > "$RCFILE"
SET_RC=$(cat "$RCFILE")
rm -f "$RCFILE"
echo "    SETROPTS CLASSACT(DIGTRING) : RC=$SET_RC"

# ----------------------------------------------------------------
# RACDCERT ADDRING
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step B: RACDCERT ADDRING($KEYRING) ID($LIBERTY_USER)"
echo "  ----------------------------------------"

tsocmd "RACDCERT ADDRING($KEYRING) ID($LIBERTY_USER)"
echo $? > "$RCFILE"
ADD_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$ADD_RC" = "0" ]; then
    echo "    RACDCERT ADDRING : OK (RC=0)"
else
    echo "    RACDCERT ADDRING : FAILED (RC=$ADD_RC)"
    CREATE_FAIL=1
fi

# ----------------------------------------------------------------
# CONNECT CA to keyring USAGE(CERTAUTH)
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step C: CONNECT CA to Keyring"
echo "  ----------------------------------------"

tsocmd "RACDCERT ID($LIBERTY_USER) CONNECT(CERTAUTH LABEL('$CA_LBL') RING($KEYRING) USAGE(CERTAUTH))"
echo $? > "$RCFILE"
CONN_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$CONN_RC" = "0" ]; then
    echo "    CONNECT CA : OK (RC=0)"
else
    echo "    CONNECT CA : FAILED (RC=$CONN_RC)"
    CREATE_FAIL=1
fi

# ----------------------------------------------------------------
# RDEFINE RDATALIB + PERMIT Liberty user
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step D: RDEFINE RDATALIB and PERMIT"
echo "  ----------------------------------------"

tsocmd "RDEFINE RDATALIB $LIBERTY_USER.$KEYRING.LST UACC(NONE)"
echo $? > "$RCFILE"
DEF_RC=$(cat "$RCFILE")
rm -f "$RCFILE"
echo "    RDEFINE RDATALIB $LIBERTY_USER.$KEYRING.LST : RC=$DEF_RC"
if [ "$DEF_RC" != "0" ]; then CREATE_FAIL=1; fi

tsocmd "PERMIT $LIBERTY_USER.$KEYRING.LST CLASS(RDATALIB) ID($LIBERTY_USER) ACCESS(READ)"
echo $? > "$RCFILE"
PERM_RC=$(cat "$RCFILE")
rm -f "$RCFILE"
echo "    PERMIT RDATALIB ($LIBERTY_USER) : RC=$PERM_RC"
if [ "$PERM_RC" != "0" ]; then CREATE_FAIL=1; fi

# ----------------------------------------------------------------
# PERMIT IRR.DIGTCERT.LISTRING CLASS(FACILITY)
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step E: PERMIT IRR.DIGTCERT.LISTRING CLASS(FACILITY)"
echo "  ----------------------------------------"

tsocmd "PERMIT IRR.DIGTCERT.LISTRING CLASS(FACILITY) ID($LIBERTY_USER) ACCESS(READ)"
echo $? > "$RCFILE"
PERM_RC=$(cat "$RCFILE")
rm -f "$RCFILE"
echo "    PERMIT IRR.DIGTCERT.LISTRING ($LIBERTY_USER) : RC=$PERM_RC"
if [ "$PERM_RC" != "0" ]; then CREATE_FAIL=1; fi

# ----------------------------------------------------------------
# SETROPTS RACLIST REFRESH
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step F: SETROPTS RACLIST(RDATALIB FACILITY DIGTRING) REFRESH"
echo "  ----------------------------------------"

tsocmd "SETROPTS RACLIST(RDATALIB FACILITY DIGTRING) REFRESH"
echo $? > "$RCFILE"
SET_RC=$(cat "$RCFILE")
rm -f "$RCFILE"
echo "    SETROPTS RACLIST(RDATALIB FACILITY DIGTRING) REFRESH : RC=$SET_RC"

# ----------------------------------------------------------------
# Final summary
# ----------------------------------------------------------------
echo ""
echo "  ========================================"
echo "    FINAL SUMMARY"
echo "  ========================================"

if [ "$CREATE_FAIL" = "1" ]; then
    echo "    RESULT : KEYRING CREATION FAILED"
    echo "    ACTION : Review errors above"
    echo "  ========================================"
    echo ""
    echo "RACF-ADDRING-FAILED: Keyring creation or authorization failed. See output above."
    exit 8
fi

echo "    RESULT         : KEYRING CREATED AND AUTHORIZED"
echo "    Keyring        : $KEYRING for $LIBERTY_USER"
echo "    CA Connected   : $CA_LBL USAGE(CERTAUTH)"
echo "    RDATALIB       : $LIBERTY_USER.$KEYRING.LST PERMIT READ"
echo "    FACILITY       : IRR.DIGTCERT.LISTRING PERMIT READ"
echo "    RACLIST        : Refreshed"
echo "  ========================================"
echo ""
echo "Phase 4 Keyring complete. Keyring created and authorized."
exit 0
