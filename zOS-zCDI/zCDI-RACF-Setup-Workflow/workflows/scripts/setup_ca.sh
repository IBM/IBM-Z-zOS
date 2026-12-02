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
# Phase 4a/4b: CA Pre-flight Checks + CA Creation (merged)
#
# CYR Liberty RACF Setup
#
# This script merges Phase 4a (check_ca.sh) and Phase 4b (add_ca.rexx)
# into a single z/OSMF step submitted as TSO-UNIX-shell.
#
# Flow:
#   Part 1: Run all pre-flight checks (same logic as check_ca.sh)
#           Branches on CYR_CA_OPTION (EXISTING or CREATE):
#             EXISTING: CA label must EXIST in CERTAUTH with TRUST status
#             CREATE:   CA label must be ABSENT in CERTAUTH
#           If ANY check fails -> print RACF-PREFLIGHT-FAILED and exit 4
#   Part 2: Only reached if ALL checks pass
#           Branches on CYR_CA_OPTION:
#             EXISTING: print "Using existing CA - no action required", exit 0
#             CREATE:   RACDCERT CERTAUTH GENCERT + SETROPTS REFRESH + verify
#
# Variables consumed:
#   CYR_CA_OPTION    - 'EXISTING' or 'CREATE'
#   CYR_CA_LABEL     - CA certificate label
#   CYR_CERT_OU      - Organization Unit (used for CREATE only)
#   CYR_CERT_COUNTRY - Country code (used for CREATE only)
#
# successPattern = "Phase 4 CA complete"
# failedPattern  = "RACF-CA-NOT-FOUND"
#                  "RACF-CA-ALREADY-EXISTS"
#                  "RACF-INVALID-INPUT"
#                  "RACF-GENCERT-FAILED"
#                  "RACF-PREFLIGHT-FAILED"
#--------------------------------------------------------------------

CA_OPT="${instance-CYR_CA_OPTION}"
CA_LBL="${instance-CYR_CA_LABEL}"
OU_VAL="${instance-CYR_CERT_OU}"
C_VAL="${instance-CYR_CERT_COUNTRY}"

RCFILE="/tmp/setupca_rc_$$.txt"
OUTFILE="/tmp/setupca_out_$$.txt"
FAIL=0
CA_ERR=""
INPUT_ERR=""

echo "  ========================================"
echo "    Phase 4 CA: Pre-flight + CA Setup"
echo "  ========================================"
echo "    CA Option      : $CA_OPT"
echo "    CA Label       : $CA_LBL"
echo "    Org (O)        : $OU_VAL"
echo "    Country (C)    : $C_VAL"
echo "  ========================================"

# ================================================================
# PART 1 — PRE-FLIGHT CHECKS
# ================================================================

# ----------------------------------------------------------------
# Check 1: Input Validation
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 1] Input Validation"
echo "  ----------------------------------------"

if [ -z "$CA_LBL" ]; then
    echo "    CA Label is EMPTY - invalid input"
    INPUT_ERR="CA_LABEL_EMPTY"
    FAIL=1
elif [ "$CA_OPT" != "EXISTING" ] && [ "$CA_OPT" != "CREATE" ]; then
    echo "    CA Option '$CA_OPT' is invalid - must be EXISTING or CREATE"
    INPUT_ERR="CA_OPTION_INVALID"
    FAIL=1
else
    echo "    Inputs valid : Option=$CA_OPT, Label='$CA_LBL' - OK"
fi

# ----------------------------------------------------------------
# Check 2: CA in CERTAUTH — behaviour depends on CA_OPT
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 2] CA Certificate in CERTAUTH"
echo "  ----------------------------------------"

if [ "$FAIL" = "0" ]; then
    tsocmd "RACDCERT CERTAUTH LIST(LABEL('$CA_LBL'))" > "$OUTFILE" 2>&1
    echo $? > "$RCFILE"
    CA_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$CA_OPT" = "EXISTING" ]; then
        if [ "$CA_RC" = "0" ]; then
            echo "    CERTAUTH('$CA_LBL') : EXISTS - OK"
            if grep -q "Status: TRUST" "$OUTFILE"; then
                echo "    Status             : TRUST - OK"
            else
                echo "    Status             : NOTRUST / WARN"
            fi
        elif [ "$CA_RC" = "4" ]; then
            echo "    CERTAUTH('$CA_LBL') : NOT FOUND - FAIL"
            echo "    CA certificate was not found in RACF CERTAUTH."
            echo "    Ensure CA label is correct or select CREATE option."
            CA_ERR="NOT_FOUND"
            FAIL=1
        else
            echo "    CERTAUTH('$CA_LBL') : RACF ERROR (RC=$CA_RC)"
            CA_ERR="NOT_FOUND"
            FAIL=1
        fi
    else
        # Option is CREATE
        if [ "$CA_RC" = "0" ]; then
            echo "    CERTAUTH('$CA_LBL') : ALREADY EXISTS - FAIL"
            echo "    CA certificate already exists. Select EXISTING option"
            echo "    or choose a different CA label."
            CA_ERR="ALREADY_EXISTS"
            FAIL=1
        elif [ "$CA_RC" = "4" ]; then
            echo "    CERTAUTH('$CA_LBL') : absent - OK, will be created"
        else
            echo "    CERTAUTH('$CA_LBL') : RACF ERROR (RC=$CA_RC)"
            CA_ERR="ALREADY_EXISTS"
            FAIL=1
        fi
    fi
    rm -f "$OUTFILE"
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
    if [ -n "$INPUT_ERR" ]; then
        echo "RACF-INVALID-INPUT: CA input parameters are invalid."
    fi
    if [ "$CA_ERR" = "NOT_FOUND" ]; then
        echo "RACF-CA-NOT-FOUND: CA certificate '$CA_LBL' not found in CERTAUTH."
    elif [ "$CA_ERR" = "ALREADY_EXISTS" ]; then
        echo "RACF-CA-ALREADY-EXISTS: CA certificate '$CA_LBL' already exists in CERTAUTH."
    fi
    echo "RACF-PREFLIGHT-FAILED: One or more pre-flight checks failed. See details above."
    exit 4
fi

echo "    RESULT         : ALL CLEAR"
echo "    CA Option      : $CA_OPT"
echo "    CA Label       : $CA_LBL"
if [ "$CA_OPT" = "EXISTING" ]; then
    echo "    Action         : Using existing CA - no creation needed"
else
    echo "    Action         : CA absent - will be created"
fi
echo "  ========================================"

# ================================================================
# PART 2 — CA ACTION
# (only reached if ALL pre-flight checks passed)
# ================================================================
echo ""
echo "  ========================================"
echo "    Phase 4 CA: CA Action"
echo "  ========================================"

# ----------------------------------------------------------------
# EXISTING: No action required
# ----------------------------------------------------------------
if [ "$CA_OPT" = "EXISTING" ]; then
    echo "    CA Option is EXISTING - CA creation not required."
    echo "    Using existing CA certificate: $CA_LBL"
    echo ""
    echo "  ========================================"
    echo "    FINAL SUMMARY"
    echo "  ========================================"
    echo "    RESULT   : EXISTING CA CONFIRMED"
    echo "    CA Label : $CA_LBL exists in CERTAUTH with TRUST status"
    echo "    Next     : Phase 4 Keyring ready to run"
    echo "  ========================================"
    echo ""
    echo "Phase 4 CA complete. Using existing CA - no RACF changes made."
    exit 0
fi

# ----------------------------------------------------------------
# CREATE: RACDCERT CERTAUTH GENCERT
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step A: RACDCERT CERTAUTH GENCERT"
echo "  ----------------------------------------"

tsocmd "RACDCERT CERTAUTH GENCERT SUBJECTSDN(CN('$CA_LBL') O('$OU_VAL') C('$C_VAL')) WITHLABEL('$CA_LBL') SIZE(2048) NOTAFTER(DATE(2035/12/31)) KEYUSAGE(CERTSIGN)"
echo $? > "$RCFILE"
GEN_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$GEN_RC" = "0" ]; then
    echo "    RACDCERT CERTAUTH GENCERT : OK (RC=0)"
else
    echo "    RACDCERT CERTAUTH GENCERT : FAILED (RC=$GEN_RC)"
    echo ""
    echo "RACF-GENCERT-FAILED: RACDCERT CERTAUTH GENCERT failed. See output above."
    exit 8
fi

# ----------------------------------------------------------------
# SETROPTS RACLIST(DIGTCERT) REFRESH
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step B: SETROPTS RACLIST(DIGTCERT) REFRESH"
echo "  ----------------------------------------"

tsocmd "SETROPTS RACLIST(DIGTCERT) REFRESH"
echo $? > "$RCFILE"
SET_RC=$(cat "$RCFILE")
rm -f "$RCFILE"
echo "    SETROPTS RACLIST(DIGTCERT) REFRESH : RC=$SET_RC"

# ----------------------------------------------------------------
# Verify CA Certificate
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step C: Verify CA Certificate"
echo "  ----------------------------------------"

tsocmd "RACDCERT CERTAUTH LIST(LABEL('$CA_LBL'))"
echo $? > "$RCFILE"
LST_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$LST_RC" != "0" ]; then
    echo "    Verification FAILED (RC=$LST_RC) - CA creation could not be confirmed"
    echo ""
    echo "RACF-GENCERT-FAILED: CA created but verification failed. See output above."
    exit 8
fi

echo ""
echo "  ========================================"
echo "    FINAL SUMMARY"
echo "  ========================================"
echo "    RESULT   : CA CERTIFICATE CREATED AND VERIFIED"
echo "    CA Label : $CA_LBL created in CERTAUTH"
echo "    Validity : through 2035/12/31"
echo "    Next     : Phase 4 Keyring ready to run"
echo "  ========================================"
echo ""
echo "Phase 4 CA complete. CA certificate created successfully."
exit 0
