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
//* zCDI Db2 Schema Provisioning - count objects under schema
//* ${instance-CYR_DB2_IDM_SCHEMA} on subsystem ${instance-CYR_DB2_SUBSYSTEM}
//*
//* Read-only query. DSNTEP2 output (SYSPRINT) goes to a USS work file
//* readable by the job owner only. The script that follows parses it
//* and deletes it.
//* Counts tables (T), views (V) and materialized query tables (M).
//**********************************************************************/
//DB2QRY   EXEC PGM=IKJEFT01,DYNAMNBR=20,REGION=0M
// EXPORT SYMLIST=*
// SET ZFSFILE='zosmf-${_workflow-workflowKey}.idmcnt'
//STEPLIB  DD DISP=SHR,DSN=${instance-CYR_DB2_HLQ}.SDSNLOAD
//SYSTSPRT DD SYSOUT=*
//SYSPRINT DD PATH='${instance-CYR_DB2_TEMP_DIR}/&ZFSFILE',
//            PATHOPTS=(OWRONLY,OCREAT,OTRUNC),
//            PATHMODE=(SIRUSR,SIWUSR),
//            FILEDATA=TEXT
//SYSUDUMP DD SYSOUT=*
//SYSTSIN  DD *
 DSN SYSTEM(${instance-CYR_DB2_SUBSYSTEM})
 RUN PROGRAM(DSNTEP2) PLAN(${instance-CYR_DB2_PLAN}) -
     LIB('${instance-CYR_DB2_RUNLIB}')
 END
//SYSIN    DD *
SELECT COUNT(*) FROM SYSIBM.SYSTABLES
 WHERE CREATOR = '${instance-CYR_DB2_IDM_SCHEMA}'
   AND TYPE IN ('T','V','M');
/*
