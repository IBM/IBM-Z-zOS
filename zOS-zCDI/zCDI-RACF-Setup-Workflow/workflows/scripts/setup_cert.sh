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
# Phase 4e/4f: Certificate Pre-flight Checks + Certificate Generation (merged)
#
# CYR Liberty RACF Setup
#
# This script merges Phase 4e (check_cert.sh) and Phase 4f (add_cert.rexx)
# into a single z/OSMF step submitted as TSO-UNIX-shell.
#
# Flow:
#   Part 1: Run all pre-flight checks (same logic as check_cert.sh)
#           Branches on CYR_KEY_STORAGE (SOFTWARE or HARDWARE)
#           for certificate label absence checks.
#           If ANY check fails -> print RACF-PREFLIGHT-FAILED and exit 4
#   Part 2: Only reached if ALL checks pass
#           Branches on CYR_KEY_STORAGE:
#             SOFTWARE: RACDCERT GENCERT SW label + CONNECT DEFAULT
#             HARDWARE: RACDCERT GENCERT RSA(PKDS) HW label + CONNECT DEFAULT
#                       + RDEFINE CSFKEYS + PERMIT Liberty user/group
#                       + SETROPTS RACLIST(CSFKEYS) REFRESH
#           SETROPTS RACLIST(DIGTCERT) REFRESH
#           RACDCERT LISTRING verify
#
# Variables consumed:
#   CYR_LIBERTY_USERID - Liberty server user ID
#   CYR_LIBERTY_GROUP  - Liberty server group
#   CYR_KEYRING        - Keyring name
#   CYR_CA_LABEL       - CA label in CERTAUTH
#   CYR_KEY_STORAGE    - 'SOFTWARE' or 'HARDWARE'
#   CYR_CERT_LABEL_SW  - Software cert label
#   CYR_CERT_LABEL_HW  - Hardware cert label
#   CYR_CERT_PKDS      - Hardware PKDS label
#   CYR_CERT_CN        - Common Name
#   CYR_CERT_OU        - Organization Unit
#   CYR_CERT_COUNTRY   - Country code
#   CYR_CERT_NOTAFTER  - Expiry date (e.g. 2027/09/25)
#
# successPattern = "Phase 4 Cert complete"
# failedPattern  = "RACF-RING-NOT-FOUND"
#                  "RACF-CERT-ALREADY-EXISTS"
#                  "RACF-INVALID-INPUT"
#                  "RACF-GENCERT-FAILED"
#                  "RACF-PREFLIGHT-FAILED"
#--------------------------------------------------------------------

LIBERTY_USER="${instance-CYR_LIBERTY_USERID}"
LIBERTY_GROUP="${instance-CYR_LIBERTY_GROUP}"
KEYRING="${instance-CYR_KEYRING}"
CA_LBL="${instance-CYR_CA_LABEL}"
STORAGE="${instance-CYR_KEY_STORAGE}"
SW_LBL="${instance-CYR_CERT_LABEL_SW}"
HW_LBL="${instance-CYR_CERT_LABEL_HW}"
PKDS_LBL="${instance-CYR_CERT_PKDS}"
CN_VAL="${instance-CYR_CERT_CN}"
SAN_DOMAIN="${instance-CYR_CERT_SAN_DOMAIN}"
SAN_DOMAIN_LC="${instance-CYR_CERT_SAN_DOMAIN_LC}"
SAN_IP="${instance-CYR_CERT_SAN_IP}"
OU_VAL="${instance-CYR_CERT_OU}"
C_VAL="${instance-CYR_CERT_COUNTRY}"
NOTAFTER_VAL="${instance-CYR_CERT_NOTAFTER}"

RCFILE="/tmp/setupcert_rc_$$.txt"
FAIL=0
MISSING_RING=""
CERT_CONFLICTS=""
INPUT_ERR=""

echo "  ========================================"
echo "    Phase 4 Cert: Pre-flight + Certificate Setup (JWT & TLS)"
echo "  ========================================"
echo "    Liberty User   : $LIBERTY_USER"
echo "    Keyring Name   : $KEYRING"
echo "    Storage Mode   : $STORAGE"
echo "    SW Cert Label  : $SW_LBL"
echo "    HW Cert Label  : $HW_LBL"
echo "    Not After Date : $NOTAFTER_VAL"
echo "    Purpose        : JWT token sign/verify (DOCSIGN) & HTTPS TLS (HANDSHAKE)"
echo "  ========================================"

# ================================================================
# PART 1 — PRE-FLIGHT CHECKS
# ================================================================

# ----------------------------------------------------------------
# Check 1: Keyring must exist
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 1] Keyring must exist for Liberty user"
echo "  ----------------------------------------"

tsocmd "RACDCERT LISTRING($KEYRING) ID($LIBERTY_USER)"
echo $? > "$RCFILE"
RING_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

if [ "$RING_RC" = "0" ]; then
    echo "    Ring $KEYRING ID($LIBERTY_USER) : EXISTS - OK"
elif [ "$RING_RC" = "4" ]; then
    echo "    Ring $KEYRING ID($LIBERTY_USER) : NOT FOUND - FAIL"
    echo "    Keyring must exist before certificates can be connected."
    MISSING_RING="$KEYRING"
    FAIL=1
else
    echo "    Ring $KEYRING ID($LIBERTY_USER) : RACF ERROR (RC=$RING_RC)"
    MISSING_RING="$KEYRING"
    FAIL=1
fi

# ----------------------------------------------------------------
# Check 2: Input validation
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 2] Input validation"
echo "  ----------------------------------------"

if [ "$STORAGE" != "SOFTWARE" ] && [ "$STORAGE" != "HARDWARE" ]; then
    echo "    Invalid CYR_KEY_STORAGE: '$STORAGE' - must be SOFTWARE or HARDWARE"
    INPUT_ERR="STORAGE_MODE_INVALID"
    FAIL=1
elif [ -z "$NOTAFTER_VAL" ]; then
    echo "    CYR_CERT_NOTAFTER date is empty - invalid input"
    INPUT_ERR="DATE_EMPTY"
    FAIL=1
elif [ "$STORAGE" = "HARDWARE" ] && [ -z "$HW_LBL" ]; then
    echo "    MISSING : CYR_KEY_STORAGE=HARDWARE but CYR_CERT_LABEL_HW is empty"
    echo "    ACTION  : Provide CYR_CERT_LABEL_HW when using HARDWARE mode"
    INPUT_ERR="HW_LABEL_EMPTY"
    FAIL=1
elif [ "$STORAGE" = "HARDWARE" ] && [ -z "$PKDS_LBL" ]; then
    echo "    MISSING : CYR_KEY_STORAGE=HARDWARE but CYR_CERT_PKDS is empty"
    echo "    ACTION  : Provide CYR_CERT_PKDS when using HARDWARE mode"
    INPUT_ERR="PKDS_LABEL_EMPTY"
    FAIL=1
else
    echo "    Storage mode and date inputs valid - OK"
fi

# ----------------------------------------------------------------
# Check 3: Certificate label(s) must be absent
# Branches on STORAGE mode - same logic as check_cert.sh
# ----------------------------------------------------------------
echo ""
echo "  [CHECK 3] Certificate label(s) must be absent"
echo "  ----------------------------------------"

CHECK_LABELS=""
if [ "$STORAGE" = "SOFTWARE" ]; then
    CHECK_LABELS="$SW_LBL"
elif [ "$STORAGE" = "HARDWARE" ]; then
    CHECK_LABELS="$HW_LBL"
fi

for LBL in $CHECK_LABELS; do
    tsocmd "RACDCERT LIST(LABEL('$LBL')) ID($LIBERTY_USER)"
    echo $? > "$RCFILE"
    CERT_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$CERT_RC" = "4" ]; then
        echo "    Cert '$LBL' ID($LIBERTY_USER) : absent - OK, will be created"
    elif [ "$CERT_RC" = "0" ]; then
        echo "    Cert '$LBL' ID($LIBERTY_USER) : ALREADY EXISTS - FAIL"
        echo "    Certificate with label '$LBL' already exists for user $LIBERTY_USER."
        CERT_CONFLICTS="$CERT_CONFLICTS $LBL"
        FAIL=1
    else
        echo "    Cert '$LBL' ID($LIBERTY_USER) : RACF ERROR (RC=$CERT_RC)"
        CERT_CONFLICTS="$CERT_CONFLICTS $LBL"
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
    echo "    RESULT   : FAILED - pre-flight checks did not pass"
    echo "    ACTION   : Correct issues below and re-run this step"
    echo "  ========================================"
    echo ""
    if [ -n "$INPUT_ERR" ]; then
        echo "RACF-INVALID-INPUT: Certificate input parameters are invalid."
    fi
    if [ -n "$MISSING_RING" ]; then
        echo "RACF-RING-NOT-FOUND: Keyring '$MISSING_RING' not found for user '$LIBERTY_USER'."
    fi
    for LBL in $CERT_CONFLICTS; do
        echo "RACF-CERT-ALREADY-EXISTS: Certificate label '$LBL' already exists for user '$LIBERTY_USER'."
    done
    echo "RACF-PREFLIGHT-FAILED: One or more pre-flight checks failed. See details above."
    exit 4
fi

echo "    RESULT         : ALL CLEAR — proceeding to certificate generation"
echo "    Keyring        : present"
echo "    Storage Mode   : $STORAGE"
echo "    Target Certs   : all labels free - will be created"
echo "  ========================================"

# ================================================================
# PART 2 — GENERATE AND CONNECT CERTIFICATES
# (only reached if ALL pre-flight checks passed)
# ================================================================
echo ""
echo "  ========================================"
echo "    Phase 4 Cert: Generating and Connecting Certificates"
echo "  ========================================"

CREATE_FAIL=0

# ----------------------------------------------------------------
# SOFTWARE: Generate SW cert + CONNECT DEFAULT
# ----------------------------------------------------------------
if [ "$STORAGE" = "SOFTWARE" ]; then
    echo ""
    echo "  ----------------------------------------"
    echo "    Step A: Generate Software Certificate ($SW_LBL)"
    echo "  ----------------------------------------"

    tsocmd "RACDCERT GENCERT ID($LIBERTY_USER) SUBJECTSDN(CN('$CN_VAL') O('$OU_VAL') C('$C_VAL')) ALTNAME(DOMAIN('$SAN_DOMAIN') DOMAIN('$SAN_DOMAIN_LC') IP($SAN_IP)) WITHLABEL('$SW_LBL') SIZE(2048) KEYUSAGE(HANDSHAKE DOCSIGN) NOTAFTER(DATE($NOTAFTER_VAL)) SIGNWITH(CERTAUTH LABEL('$CA_LBL'))"
    echo $? > "$RCFILE"
    GEN_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$GEN_RC" = "0" ]; then
        echo "    RACDCERT GENCERT SW : OK (RC=0)"
    else
        echo "    RACDCERT GENCERT SW : FAILED (RC=$GEN_RC)"
        CREATE_FAIL=1
    fi

    echo ""
    echo "  ----------------------------------------"
    echo "    Step B: Connect SW Certificate to Keyring (DEFAULT)"
    echo "  ----------------------------------------"

    tsocmd "RACDCERT CONNECT(ID($LIBERTY_USER) LABEL('$SW_LBL') RING($KEYRING) DEFAULT USAGE(PERSONAL)) ID($LIBERTY_USER)"
    echo $? > "$RCFILE"
    CONN_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$CONN_RC" = "0" ]; then
        echo "    CONNECT SW CERT : OK (RC=0, DEFAULT: YES)"
    else
        echo "    CONNECT SW CERT : FAILED (RC=$CONN_RC)"
        CREATE_FAIL=1
    fi
fi

# ----------------------------------------------------------------
# HARDWARE: Generate HW PKDS cert + CONNECT DEFAULT + CSFKEYS
# ----------------------------------------------------------------
if [ "$STORAGE" = "HARDWARE" ]; then
    echo ""
    echo "  ----------------------------------------"
    echo "    Step C: Generate Hardware Certificate ($HW_LBL)"
    echo "  ----------------------------------------"

    tsocmd "RACDCERT GENCERT ID($LIBERTY_USER) SUBJECTSDN(CN('$CN_VAL') O('$OU_VAL') C('$C_VAL')) ALTNAME(DOMAIN('$SAN_DOMAIN') DOMAIN('$SAN_DOMAIN_LC') IP($SAN_IP)) WITHLABEL('$HW_LBL') SIZE(2048) RSA(PKDS('$PKDS_LBL')) KEYUSAGE(HANDSHAKE DOCSIGN) NOTAFTER(DATE($NOTAFTER_VAL)) SIGNWITH(CERTAUTH LABEL('$CA_LBL'))"
    echo $? > "$RCFILE"
    GEN_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$GEN_RC" = "0" ]; then
        echo "    RACDCERT GENCERT HW : OK (RC=0)"
    else
        echo "    RACDCERT GENCERT HW : FAILED (RC=$GEN_RC)"
        CREATE_FAIL=1
    fi

    echo ""
    echo "  ----------------------------------------"
    echo "    Step D: Connect HW Certificate to Keyring (DEFAULT)"
    echo "  ----------------------------------------"

    tsocmd "RACDCERT CONNECT(ID($LIBERTY_USER) LABEL('$HW_LBL') RING($KEYRING) DEFAULT USAGE(PERSONAL)) ID($LIBERTY_USER)"
    echo $? > "$RCFILE"
    CONN_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"

    if [ "$CONN_RC" = "0" ]; then
        echo "    CONNECT HW CERT : OK (RC=0, DEFAULT: YES)"
    else
        echo "    CONNECT HW CERT : FAILED (RC=$CONN_RC)"
        CREATE_FAIL=1
    fi

    # ----------------------------------------------------------------
    # CSFKEYS profile for PKDS key label
    # Allows Liberty (LIBERTY_USER / LIBERTY_GROUP) to invoke CSNDDSG
    # (digital sign) against the hardware key at runtime.
    # Without this, ICSF returns RC=8 reason=16004 and JWT signing
    # fails with IBMJCEHybridException at login.
    # ----------------------------------------------------------------
    echo ""
    echo "  ----------------------------------------"
    echo "    Step D2: CSFKEYS Profile for PKDS Key Label"
    echo "    Allows Liberty user/group to invoke CSNDDSG at runtime"
    echo "  ----------------------------------------"

    tsocmd "RDEFINE CSFKEYS $PKDS_LBL UACC(NONE)"
    echo $? > "$RCFILE"
    DEF_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
    # RC=0 = created, RC=4 = already exists (both acceptable)
    if [ "$DEF_RC" = "0" ] || [ "$DEF_RC" = "4" ]; then
        echo "    RDEFINE CSFKEYS $PKDS_LBL : OK (RC=$DEF_RC)"
    else
        echo "    RDEFINE CSFKEYS $PKDS_LBL : FAILED (RC=$DEF_RC)"
        CREATE_FAIL=1
    fi

    tsocmd "PERMIT $PKDS_LBL CLASS(CSFKEYS) ID($LIBERTY_USER) ACCESS(READ)"
    echo $? > "$RCFILE"
    PERM_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
    echo "    PERMIT CSFKEYS ID($LIBERTY_USER) : RC=$PERM_RC"
    if [ "$PERM_RC" != "0" ]; then CREATE_FAIL=1; fi

    tsocmd "PERMIT $PKDS_LBL CLASS(CSFKEYS) ID($LIBERTY_GROUP) ACCESS(READ)"
    echo $? > "$RCFILE"
    PERM_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
    echo "    PERMIT CSFKEYS ID($LIBERTY_GROUP) : RC=$PERM_RC"
    if [ "$PERM_RC" != "0" ]; then CREATE_FAIL=1; fi

    tsocmd "SETROPTS RACLIST(CSFKEYS) REFRESH"
    echo $? > "$RCFILE"
    SET_RC=$(cat "$RCFILE")
    rm -f "$RCFILE"
    echo "    SETROPTS RACLIST(CSFKEYS) REFRESH : RC=$SET_RC"

    echo ""
    echo "  ----------------------------------------"
    echo "    Verify CSFKEYS Profile"
    echo "  ----------------------------------------"
    tsocmd "RLIST CSFKEYS $PKDS_LBL AUTHUSER"
fi

# ----------------------------------------------------------------
# SETROPTS RACLIST(DIGTCERT) REFRESH
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step E: SETROPTS RACLIST(DIGTCERT) REFRESH"
echo "  ----------------------------------------"

tsocmd "SETROPTS RACLIST(DIGTCERT) REFRESH"
echo $? > "$RCFILE"
SET_RC=$(cat "$RCFILE")
rm -f "$RCFILE"
echo "    SETROPTS RACLIST(DIGTCERT) REFRESH : RC=$SET_RC"

# ----------------------------------------------------------------
# Verify Keyring and Certificates
# ----------------------------------------------------------------
echo ""
echo "  ----------------------------------------"
echo "    Step F: Verify Keyring and Certificates"
echo "  ----------------------------------------"

tsocmd "RACDCERT LISTRING($KEYRING) ID($LIBERTY_USER)"
echo $? > "$RCFILE"
LST_RC=$(cat "$RCFILE")
rm -f "$RCFILE"

# ----------------------------------------------------------------
# Final summary
# ----------------------------------------------------------------
echo ""
echo "  ========================================"
echo "    FINAL SUMMARY"
echo "  ========================================"

if [ "$CREATE_FAIL" = "1" ] || [ "$LST_RC" != "0" ]; then
    echo "    RESULT : CERTIFICATE SETUP FAILED"
    echo "    ACTION : Review errors above"
    echo "  ========================================"
    echo ""
    echo "RACF-GENCERT-FAILED: Certificate generation or connection failed. See output above."
    exit 8
fi

echo "    RESULT   : CERTIFICATES GENERATED AND CONNECTED"
echo "    Keyring  : $KEYRING for $LIBERTY_USER"
echo "    Storage  : $STORAGE"
echo "  ========================================"
echo ""
echo "Phase 4 Cert complete. Certificates generated and connected."
exit 0
