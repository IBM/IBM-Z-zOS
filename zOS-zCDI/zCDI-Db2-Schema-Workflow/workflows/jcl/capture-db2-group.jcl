//*                                                                   */
//* Copyright 2026 IBM Corp.                                          */
//*                                                                   */
//* Licensed under the Apache License, Version 2.0 (the "License");   */
//* you may not use this file except in compliance with the License.  */
//* You may obtain a copy of the License at                           */
//*                                                                   */
//* http://www.apache.org/licenses/LICENSE-2.0                        */
//*                                                                   */
//* Unless required by applicable law or agreed to in writing,        */
//* software distributed under the License is distributed on an       */
//* "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND,      */
//* either express or implied. See the License for the specific       */
//* language governing permissions and limitations under the License. */
//*                                                                   */
//**********************************************************************/
//* zCDI Db2 Schema Provisioning - Phase 1a
//* Capture -DISPLAY GROUP for subsystem ${instance-CYR_DB2_SUBSYSTEM}
//*
//* Output goes to a USS work file readable by the job owner only.
//* Phase 1b (check_db2_version.sh) parses and then deletes the file.
//* No SQL is executed and nothing in Db2 is changed.
//**********************************************************************/
//DB2GRP   EXEC PGM=IKJEFT01,DYNAMNBR=20,REGION=0M
// EXPORT SYMLIST=*
// SET ZFSFILE='zosmf-${_workflow-workflowKey}.db2grp'
//STEPLIB  DD DISP=SHR,DSN=${instance-CYR_DB2_HLQ}.SDSNLOAD
//SYSTSPRT DD PATH='${instance-CYR_DB2_TEMP_DIR}/&ZFSFILE',
//            PATHOPTS=(OWRONLY,OCREAT,OTRUNC),
//            PATHMODE=(SIRUSR,SIWUSR),
//            FILEDATA=TEXT
//SYSPRINT DD SYSOUT=*
//SYSUDUMP DD SYSOUT=*
//SYSTSIN  DD *
 DSN SYSTEM(${instance-CYR_DB2_SUBSYSTEM})
 -DISPLAY GROUP
 END
/*
