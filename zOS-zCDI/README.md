# Workflows for IBM Z Crypto Discovery and Inventory (zCDI)

IBM Z Crypto Discovery and Inventory (zCDI) discovers and inventories the cryptography that is used on IBM Z. These z/OSMF workflows provide automated configuration and provisioning of zCDI on z/OS.

A detailed documentation of how to use the installation workflows can be found in the zCDI Installation and Configuration Guide, Chapter 5, "Installing and Configuring zCDI on z/OS".

## Prerequisites

- z/OS system with z/OSMF configured and running. The z/OSMF workflow instance must be executed on the same z/OS system (LPAR) where the active z/OSMF server is running, or `/tmp` must be mounted in a shared file system accessible by all sysplex members.
- RACF as the security manager
- zCDI installed through SMP/E (`/usr/lpp/IBM/cyr` by default), including the `base` directory with `server.xml`, `apps`, and the Data Receiver assets in `base/DR`
- WebSphere Liberty for z/OS installed
- 64-bit Java 25 or later is required. The Liberty workflow checks that `<CYR_java_home>/bin/java` exists and is executable, and fails if the Java version is earlier than 25. It does not verify that Java is 64-bit.
- Db2 for z/OS V13 or later, with the zCDI SQL members uploaded to the dataset named in `CYR_SQL_PDS`
- ICSF and the IBM-supplied CSFSERV profiles, if you use HARDWARE key storage (`CYR_KEY_STORAGE=HARDWARE`)
- A target PROCLIB dataset (`CYR_proclib_dsname`) that is in the active JES PROCLIB concatenation
- Two zFS file systems, allocated and mounted by the storage administrator before the Liberty workflow is run (`/etc/cyr` and `/var/cyr` by default)
- A user ID with the authority that each workflow requires (RACF SPECIAL for the RACF workflow, Db2 SYSADM or equivalent for the Db2 workflow)

## Move the Workflows to z/OS

Each workflow is also provided as a PAX archive in this directory. Download the archives, transfer them to z/OS in binary mode, and unpack each one into its own directory.

| Workflow | PAX archive | Target directory (example) |
|----------|-------------|----------------------------|
| RACF | `zcdi_racf_workflow.pax` | `/u/ibmuser/zCDIworkflows/RACF` |
| Db2 | `zcdi_db2_workflow.pax` | `/u/ibmuser/zCDIworkflows/DB2` |
| Liberty Server (App) | `zcdi_app_workflow.pax` | `/u/ibmuser/zCDIworkflows/App` |

Replace `ibmuser` and the host name in the examples with your own user ID and z/OS host name. Use a user ID that has write access to the target directories.

### Step 1: Transfer the PAX files with SFTP

From the workstation where you downloaded the PAX files:

```
sftp <userid>@<zos_hostname>
lcd /path/to/downloaded/pax
cd /tmp
put zcdi_racf_workflow.pax
put zcdi_app_workflow.pax
put zcdi_db2_workflow.pax
bye
```

SFTP transfers the files as binary by default. If you use another transfer tool, make sure the transfer mode is binary.

### Step 2: Unpack the PAX files on z/OS

Open a z/OS UNIX shell (for example, with SSH or OMVS) and run the following commands:

```
# RACF workflow
mkdir -p /u/ibmuser/zCDIworkflows/RACF
cd /u/ibmuser/zCDIworkflows/RACF
pax -rvf /tmp/zcdi_racf_workflow.pax

# Db2 workflow
mkdir -p /u/ibmuser/zCDIworkflows/DB2
cd /u/ibmuser/zCDIworkflows/DB2
pax -rvf /tmp/zcdi_db2_workflow.pax

# Liberty server (App) workflow
mkdir -p /u/ibmuser/zCDIworkflows/App
cd /u/ibmuser/zCDIworkflows/App
pax -rvf /tmp/zcdi_app_workflow.pax
```

You can remove the PAX files from `/tmp` after they are unpacked.

### Step 3: Get started with the workflows

1. Review and edit the sample properties file for each workflow. See [Properties Files](#properties-files).
2. In z/OSMF, open the **Workflows** task and create a workflow from the workflow definition file in the directory where you unpacked it (`setupZcdiRacf.xml`, `setupZcdiDb2.xml`, or `provisionZcdiServer.xml`).
   - **System Selection:** Set the **System** field to the z/OS system (LPAR) where the active z/OSMF server is running. If z/OSMF is hosted on one system (e.g., `C09`) and the target **System** is set to another (e.g., `C0D`) while `/tmp` is a system-unique TFS/zFS, shell-based steps will fail to locate generated wrapper scripts in `/tmp`.
3. Run the workflows in the order that is described in [Workflow Structure](#workflow-structure): RACF, then Db2, then Liberty Server.

## Workflow Structure

Each workflow has its own folder. The folder contains a `workflows/` directory (workflow definition, steps, scripts, JCL, and schema) and a `properties/` directory (sample input properties file).

Run the workflows in the following order. Each one requires the previous one to be complete.

| Order | Folder | Workflow file | Description | Executed by (user level) |
|-------|--------|---------------|-------------|--------------------------|
| 1 | `zCDI-RACF-Setup-Workflow` | `setupZcdiRacf.xml` | Creates the RACF groups, user IDs, started task profiles, application and role profiles, key ring, certificates, and ICSF and AES key authorizations (8 phases). | Security administrator with RACF SPECIAL authority |
| 2 | `zCDI-Db2-Schema-Workflow` | `setupZcdiDb2.xml` | Builds the zCDI database schema: tables, indexes, stored procedures, materialized views, and seed data (3 phases). | Db2 systems programmer or administrator with Db2 setup-level access (SYSADM or equivalent) |
| 3 | `zCDI-Liberty-Server-Workflow` | `provisionZcdiServer.xml` | Provisions and configures the zCDI WebSphere Liberty server and the CDP Data Receiver, deploys the started task procedures, and guides you through starting and verifying the server (7 steps). | z/OS system programmer with authority to update PROCLIB, write to the zFS file systems, and issue MVS `START` commands |

## Properties Files

Sample properties files are available in the `properties/` directory of each workflow:

**Installation Properties:**
- `zCDI-RACF-Setup-Workflow/properties/zcdi_racf_install.properties` - For RACF security setup
- `zCDI-Db2-Schema-Workflow/properties/zcdi_db2_install.properties` - For Db2 schema provisioning
- `zCDI-Liberty-Server-Workflow/properties/zcdi_app_install.properties` - For Liberty server provisioning

Copy each sample file to a writable location and adjust the values to match your environment before you create the workflow. The workflow definition files can be used without modification. Values marked `*** REQUIRED ***` must be replaced.

### Main Provisioning Workflows

**RACF Security Setup:**
- `setupZcdiRacf.xml` - Provisions all RACF groups, user IDs, started task profiles, SERVER, APPL and EJBROLE profiles, key ring, certificates, ICSF permits, and the AES password encryption key
  - Every step runs pre-flight checks and does not change RACF unless all checks pass
  - Phase 1: groups (1a), Angel and Liberty user IDs (1b), and the optional WSGUEST group and user (1c, skipped if WSGUEST already exists)
  - Phase 2: STARTED profiles (2a) and SERVER class `BBG.*` profiles (2b). Both the Angel and Liberty STARTED profiles are defined with `TRUSTED(NO)`.
  - Phase 3: APPL profile (3a) and EJBROLE ADMIN and USER profiles (3b)
  - Phase 4: CA certificate, either an existing one or a new one (4a), key ring (4b), and the server certificate used for JWT signing and TLS (4c)
  - Phase 5: ICSF CSFSERV permits. Only used when `CYR_KEY_STORAGE=HARDWARE`. In SOFTWARE mode the step completes with no RACF changes.
  - Phase 6: AES password encryption key certificate
  - Phase 7: connects existing admin and application user IDs to the admin and user groups. This workflow does not create these users.
  - Phase 8: instruction-only handoff that lists the values to carry into the Liberty server workflow

**Db2 Schema:**
- `setupZcdiDb2.xml` - Runs the zCDI SQL members against the target Db2 subsystem using IKJEFT01 and DSNTEP2
  - Requires Db2 V13 or later and an empty target schema
  - Phase 1 (read-only pre-flight): Db2 group status, Db2 version, libraries and SQL members, and a check that the target schema is empty
  - Phase 2: substitutes the storage tokens (`CYR_DB2_STOGROUP`, `CYR_DB2_BUFFERPOOL`, `CYR_DB2_DSSIZE`, `CYR_DB2_DSSIZEX`) in the DDL, then runs the 8 SQL members in order: `CYRIDMIN`, `CYRIDMDT`, `CYRCFGIN`, `CYRCFGDT`, `CYRPROCS`, `CYRIDMVW`, `CYRSTGIN`, `CYRSTGDT`
  - Phase 3: counts and verifies the objects in the schema (3a, 3b), and lists the Db2 values to carry into the Liberty server workflow (3c)
  - Optional separation of duties: set `CYR_DB2_ADMIN` and `CYR_DB2_APPROVER` to assign the Db2 steps to specific user IDs
  - This workflow does not grant the Liberty connection user access to the zCDI tables. Have your Db2 administrator do this before you start the Liberty server, unless your SQL members already do it.

**Liberty Server:**
- `provisionZcdiServer.xml` - Seven steps:
  1. Verify prerequisites: SMP/E base, Data Receiver assets, Liberty install, Java, user IDs, zFS mounts and write access, and the Db2 JDBC driver
  2. Create the server directories and the symbolic links to the SMP/E base (`server.xml`, `apps`)
  3. Provision the CDP Data Receiver instance under `<CYR_runtime_dir>/DR`, then start it and check its status
  4. Step 4a: generate the server configuration files (`bootstrap.properties`, `server.env`, `jvm.options`, `java.security`)
  5. Step 4b: patch the Db2 connection and the AES-encoded Db2 password into `server.env`
  6. Step 5: deploy the Angel and Server started task procedures to PROCLIB. Set the maximum record length to 80 on the submit page, and do not use Edit JCL.
  7. Step 6: start and verify the server. The workflow gives you the MVS `START` commands for the Angel (6a) and Liberty server (6b) STCs, and the verification script checks `messages.log` for `CWWKF0011I`. You issue the `START` commands yourself.
  - When the server is up, the zCDI UI is available at `https://<CYR_hostname>:<CYR_https_port>/zcdi-ui/`

### Values Carried Between Workflows

- RACF workflow Phase 8 lists the values to enter in `zcdi_app_install.properties`: user IDs, groups, started task names, SAF prefix, key ring, certificate and AES key labels, and key ring type.
  - Key ring type: `JCERACFKS` for SOFTWARE key storage, `JCEHYBRIDRACFKS` (recommended) for HARDWARE key storage.
  - The sample Liberty properties file defaults `CYR_keyring_type` to `JCEHYBRIDRACFKS`, and the sample RACF properties file defaults `CYR_KEY_STORAGE` to `SOFTWARE`. Make them consistent for your site.
- Db2 workflow Phase 3c lists the Db2 values for the Liberty workflow. `CYR_DB2_IDM_SCHEMA` must match `CYR_idm_schema`.
  - `CYR_DB2_SUBSYSTEM` is the Db2 SSID. The Liberty property `CYR_db2_subsystem` is the Db2 location name. Use the `LOCATION` value from `-DISPLAY DDF` if it differs from the SSID.
  - You must get the Db2 host, port, connection user ID, and JDBC driver path from your Db2 administrator.
- Db2 password encoding (`CYR_db2_password`, an AES-encoded `{aes}...` string):
  - SOFTWARE key storage: run `securityUtility encode` after RACF Phase 8, using the command shown there.
  - HARDWARE key storage: encode in Liberty workflow Step 4b, after Step 4a has generated `java.security`. Enter a placeholder value in the properties file until then.

## Troubleshooting

### Shell Step Failure: FSUM7351 / OSHELL Exit Status = 127 on `/tmp/-scriptShellFile.sh`

| Field | Description |
|---|---|
| **Symptom** | A workflow step executed as a UNIX shell script (such as RACF Phase 4a `setup_ca.sh`) fails with `OSHELL Exit Status = 127` and `FSUM7351 not found on /<SYSNAME>/tmp/-scriptShellFile.sh`. |
| **Cause** | The workflow instance was created with a **System** value pointing to an LPAR different from the one hosting the active z/OSMF instance, and `/tmp` is mounted as a system-specific / unshared file system (TFS or local zFS). z/OSMF writes the temporary script wrapper to `/tmp` on its host LPAR, making it inaccessible to the target LPAR where OSHELL executes. |
| **Resolution** | Recreate the workflow instance on the z/OSMF server running on the target LPAR and select that target LPAR in the **System** field. Alternatively, ensure `/tmp` is in a shared file system accessible across all sysplex members. |

## Change Notes

### Initial release

- RACF security setup workflow (8 phases)
- Db2 schema provisioning workflow (3 phases)
- Liberty server provisioning workflow (7 steps)
