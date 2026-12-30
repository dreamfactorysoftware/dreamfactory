# DreamFactory installation scripts.

This directory contains an automated installer package `dfsetup.run` which will run on the following operating systems:

* RHEL / CentOS / Oracle Linux / AlmaLinux / Rocky Linux 8, 9 & 10
* Debian 12/13
* Fedora 39+
* Ubuntu 22/24

Simply run the installer with `sudo ./dfsetup.run`.

### Installation Requirements

For this wizard to work properly several conditions must be met:

* The wizard will be run on a fresh operating system installation. If you use these installers in conjunction with an existing Linux environment, the installer may skip some installation steps and you may need to manually perform additional configuration.
* DreamFactory will be the only web application running on this server. If you intend to run other sites using virtual hosts you will need to adjust the configuration to suit this requirement.
* The executing user must be able to use sudo(su) to run the installer.
* If you want to use MySQL, PostgreSQL, or MS SQL Server for the system database, you'll be prompted to provide an **existing** database name, database username, and database password. DreamFactory cannot automatically create the database and user because it lacks administrative access to your database. Therefore before running the installer, create a database (you can name it anything), and then create a user with privileges allowing for the creation and modification of tables, as well as the usual CRUD (create, retrieve, update, delete) operations.

## Installation Options

You will be greeted with a menu asking you if you would like to add any additional installation options (For example, Oracle db drivers, or using an Apache web server). You may choose as many as you wish by simply typing them in at the prompt (e.g `1,4` will install the necessary Oracle extensions and Apache). If you do not use these options, the script will install the Nginx web server, DreamFactory, and the required system and PHP extensions, but will **not install a database server**. During the script's execution you have the option to choose the SQLite database for your DreamFactory system database, which does not require any additional installation or configuration steps.

### Installing MySQL

Selecting option 5 at the prompt will result in installation of the MariaDB database. It will be used to house the system database. You can pass the option like this:

If you do not provide this option then the script assumes you've already installed a database server and have root access to it. You'll be prompted to choose one of the following supported system databases:

* MySQL
* Postgres
* SQLite
* MS SQL Server

### Enabling Oracle

Selecting option 1 at the initial menu prompt will result in installation of PHP's Oracle (oci8) extension. You will need to supply a Silver or Gold license files to enable this functionality. If you choose this option you'll be prompted to identify the location of the the Oracle instant client zip files by providing an absolute path. Due to licensing restrictions we are unable to include these files with the installer, however you can download these files from [here](https://www.oracle.com/technetwork/topics/linuxx86-64soft-092277.html).

After navigating to the Oracle website you'll want to download the basic and sdk instant client files:

* instantclient-basic-linux.x64-21.9.0.0.0dbru.zip
* instantclient-sdk-linux.x64-21.9.0.0.0dbru.zip

For RPM based systems you'll want to download next files:

* oracle-instantclient-basic-21.9.0.0.0-1.el8.x86_64.rpm
* oracle-instantclient-devel-21.9.0.0.0-1.el8.x86_64.rpm

You should not unzip these files. Just upload them to your server and write down the absolute path to their location as you'll need to supply this path during the installation process.

The script was tested using Oracle driver versions 19.18 and 21.9.

### Enabling IBM DB2

Selecting option 2 at the initial menu prompt will result in installation of PHP's IBM DB2 (ibm_db2/pdo_ibm) extension.
Due to licensing restrictions we are unable to include these files with the installer, however you can download these files from [here](https://www.ibm.com/support/pages/download-initial-version-115-clients-and-drivers). This download requires you to register for a free account with IBM.

After navigating to the IBM website you'll want to download the "IBM Data Server Driver Package (Linux AMD64 and Intel EM64T)" file:

* ibm_data_server_driver_package_linuxx64_v11.5.tar.gz

You should not unzip these files. Just upload them to your server and write down the absolute path to their location as you'll need to supply this path during the installation process.

### Enabling Cassandra

Selecting option 3 at the initial menu prompt will result in installation of PHP's Cassandra extension.

### Installing Apache

Selecting option 4 at the initial menu prompt will result in the Apache 2 web server being installed instead of the default Nginx web server. Please note that if you opt for setting up Apache 2 as your default web server on Fedora, it might already be pre-installed. In such a scenario, the installation process for Apache 2 will be omitted.

### Installing Specific DreamFactory Version

Selecting option 6 at the initial menu prompt will install a specific version of DreamFactory. The installer will then ask you which version you would like to install. Please provide the version you wish to install (e.g. `4.9.0`) at the prompt. If this option is not selected, the latest available version of DreamFactory will be installed.

### Supplying Multiple Options

Supply multiple options at the menu prompt by comma separating the options you wish and press Enter (e.g. `1,4,5`).

### Installing a Commercial Version

These installers support both OSS and commercial DreamFactory versions. As part of the installation process you'll be asked if you'd like to upgrade the instance using our commercial Composer files:

    Would you like to upgrade your instance? [Yy/Nn]

If you choose yes (`Y` or `y`), you'll be prompted to enter the location of your commercial license files:

    Enter path to license files: [./]
    /home/ubuntu/

It is important that all three license files reside in the designated directory, including `composer.json`, `composer.lock`, and `composer.json-dist`. If any of the three are missing, the installer will ignore the upgrade step and continue.

When upgrading you'll also need to provide your license key:

    Please provide your license key:

Neglecting to provide this key will cause the upgrade process to fail, so please have it on hand before starting the installer. If you've misplaced the key, contact support for assistance.

### Accessing Your DreamFactory Installation

After finishing the installation process you can access to DreamFactory by typing your IP address or localhost in the browser. You should be directed to the login page of the admin application.

### Request Statistics Roll-up

When `/etc/cron.d` exists and df-scheduler is not installed, the installer (and the upgrade option) writes `/etc/cron.d/df-stats`, which runs `php artisan df:stats rollup --scheduled` every five minutes as the owner of `/opt/dreamfactory/storage` (the web server's user). Closed days are then stored and reports sent also while no requests come in. With df-scheduler, its `schedule:run` entry starts the same roll-up and the file is not written.

### Enabling Simba Trino ODBC

Selecting the Simba Trino ODBC option (when prompted during installation) will result in the installation of the Simba Trino ODBC driver. Due to licensing restrictions, we are unable to include these files with the installer. You must obtain the Simba Trino ODBC driver and license file from your vendor (e.g., [insightsoftware](https://insightsoftware.com/drivers/trino-odbc-jdbc/)).

After obtaining the files, upload them to your server and note the absolute path to their location. You will need to supply this path during the installation process when prompted.

You will need:

* Simba Trino ODBC driver package for your OS (e.g. `SimbaTrinoODBC-<version>.deb` or `SimbaTrinoODBC-<version>.rpm`)
* SimbaTrinoODBCDriver.lic license file

**Example steps:**

1. Download the Simba Trino ODBC driver and license file from your vendor portal.
2. Upload the `.deb` or `.rpm` file and the `SimbaTrinoODBCDriver.lic` file to your server (e.g., `/tmp`).
3. When prompted during installation, enter the absolute path to the driver package file (e.g., `/tmp/SimbaTrinoODBC-2.0.0.1000-Debian-64bit.deb`).
4. When prompted, enter the absolute path to the `SimbaTrinoODBCDriver.lic` file (e.g., `/tmp/SimbaTrinoODBCDriver.lic`).

The installer will install the driver and move the license file to `/opt/simba/trinoodbc/lib/64/` automatically.

**Note:**
- The installer does not download the driver for you. You must obtain it from your vendor.
- The script was tested with Simba Trino ODBC driver version 2.0.0.1000 and later.
- If you encounter issues, ensure the driver and license file paths are correct and accessible.

## Windows Server (IIS)

`install-dreamfactory-win.ps1` is an unattended installer for Windows Server 2019, 2022 and 2025. It follows the [Windows installation guide](https://docs.dreamfactory.com/getting-started/installing-dreamfactory/windows-installation) step by step: IIS role and CGI feature, Git, the Visual C++ runtime, the URL Rewrite module, PHP 8.3 NTS, the SQL Server ODBC drivers and `sqlsrv`/`pdo_sqlsrv` extensions, Composer, the DreamFactory code and dependencies, the IIS site, and a verification pass against the running site. It was verified on Windows Server 2025 with DreamFactory 7.7.1.

Run it from an elevated PowerShell prompt, or through a cloud run-command agent such as AWS Systems Manager (it works as `SYSTEM`):

```powershell
.\install-dreamfactory-win.ps1 -AdminEmail you@yourcompany.com -AdminPassword 'AtLeast16Characters' -AdminPhone 000-000-0000
```

For a commercial install, point it at the folder holding your `composer.json`, `composer.json-dist` and `composer.lock` and pass your license key:

```powershell
.\install-dreamfactory-win.ps1 -AdminEmail you@yourcompany.com -AdminPassword 'AtLeast16Characters' -AdminPhone 000-000-0000 `
  -DfRef 7.7.1 -ComposerFilesDir C:\df-install\commercial -LicenseKey YOUR_KEY
```

Notes:

* The script is idempotent. Each phase (`Prep`, `Php`, `SqlServer`, `Composer`, `DreamFactory`, `Iis`, `Stats`, `Verify`) records a marker in `C:\df-install\state\` and is skipped on re-run; pass `-Phase <name>` to run one phase on its own. The log is `C:\df-install\install.log`.
* SQL Server support is installed by default: Microsoft ODBC Driver 17 and 18 and the `sqlsrv`/`pdo_sqlsrv` extensions for the installed PHP version from the msphpsql release given by `-SqlsrvVersion` (default 5.13.3). Pass `-SkipSqlServer` to leave them out. When the phase runs after the site exists it restarts IIS so FastCGI picks up the extensions.
* The `Stats` phase prepares request statistics (for administrators and licence reports): it sets `DF_STATS_INTERNAL_BASE_URL`, `DF_SCRIPTING_INTERNAL_BASE_URL` and `MCP_INTERNAL_BASE_URL` to `http://127.0.0.1:<SitePort>` unless `.env` already sets them, registers the scheduled task `DreamFactory request statistics`, which runs `php artisan df:stats rollup --scheduled` every 15 minutes as `LOCAL SERVICE` (IIS php-cgi cannot do this work after a response is sent), and adds `storage\framework\stats` to the Microsoft Defender exclusions when Defender is present. Pass `-SkipStatsTask` or `-SkipDefenderExclusion` to leave either out. A step of this phase that fails is logged as a warning with the manual step; it never stops the install.
* It runs the site under the application pool identity rather than a local Administrator account, registers the FastCGI handler with `appcmd` instead of PHP Manager, and defaults to SQLite for the system database. See the guide for the manual procedure and the differences.
* `AdminEmail` is required and must be a real address. `AdminPassword` must be at least 16 characters.
* `AdminPassword` and `LicenseKey` are never echoed or written to the log. A `GithubToken`, if needed for private Composer repositories, is passed to Composer through the environment only.
* Run `Get-Help .\install-dreamfactory-win.ps1 -Full` for every parameter, including PHP version and directory overrides.

## Sign-in Request Limits

The nginx site configuration the installer writes (`/etc/nginx/sites-available/default` on Ubuntu and Debian, `/etc/nginx/conf.d/dreamfactory.conf` on RHEL-family systems and Fedora) limits the sign-in and password requests each client address can send: `POST` requests to `user/session` and `system/admin/session`, `POST`, `PUT` and `PATCH` requests to `user/password`, `system/admin/password`, `user/profile`, `system/admin/profile` and `user/register` under `/api/` (with any API version, with or without `/index.php`, a trailing slash or a query string; another API prefix of one path segment set with `DF_API_ROUTE_PREFIX` is counted the same way), and `POST` requests to `/mcp/<service>/login`, `/aauth/interact` and `/aauth/grants`. Other requests are not counted, including session checks, token refreshes and sign-outs. A client address may send 10 of these requests per second with bursts of up to 20 more, and 10 at the same time. DreamFactory checks HTTP Basic credentials (`Authorization: Basic`) like a sign-in on every API call, so requests that carry them count toward the limit of 10 at the same time as well, on any path, but not toward the rate. Requests over a limit get HTTP `429` with `Retry-After` and a JSON error body from nginx. The requests that pass are subject to DreamFactory's own failed login limits (`DF_LOGIN_MAX_ATTEMPTS`, `DF_LOGIN_MAX_ATTEMPTS_PER_IP` and `DF_LOGIN_DECAY_SECONDS` in `.env`).

* To change the limits, edit `rate=` on the `limit_req_zone` line, `burst=` on the `limit_req` line and the number on the `limit_conn` line, then run `sudo nginx -t && sudo systemctl reload nginx`. Comment out the `limit_req` or `limit_conn` line to turn that limit off. nginx records requests over a limit in its error log at the `warn` level, which the default `error` level of the `error_log` directive leaves out. Raise the limits when one address signs in many users or processes at once, for example an application server that signs users in on their behalf, or sends many API calls at once with HTTP Basic credentials (signing in once with `user/session` and sending the session token avoids a password check on each call).
* Behind a reverse proxy, load balancer or CDN, every request comes from the proxy's address. Uncomment the `real_ip_header`, `real_ip_recursive` and `set_real_ip_from` lines, with one `set_real_ip_from` line per proxy address or CIDR range, and list the same entries, comma-separated, in `DF_LOGIN_TRUSTED_PROXIES` in `.env`. Both limits then count each client by the last address in `X-Forwarded-For` that is not listed; behind a chain of proxies, such as a CDN in front of a load balancer, list every proxy in the chain. PHP still gets the connecting address. With Cloudflare, list Cloudflare's published ranges (https://www.cloudflare.com/ips/) the same way; nginx can read `CF-Connecting-IP` instead (`real_ip_header CF-Connecting-IP;`), while DreamFactory's own limits read `X-Forwarded-For`.
* The installer writes the site configuration during installation only. To add the limits to an existing nginx server, copy the two `map` blocks and the `limit_req_zone` and `limit_conn_zone` lines (above the `server` block), the `limit_*`, `error_page 599` and `real_ip_*` lines and the `location @df_login_limited` block (inside it), and the two `fastcgi_param REMOTE_*` lines of the `index.php` location from the installer script for your system. Servers installed with earlier versions of the installer have a `limit_req_zone ... zone=mylimit` line and two `location /api/v2/user/session` and `location /api/v2/system/admin/session` blocks; remove them when adding these lines, so that session checks and token refreshes on those paths are not limited.
* With the Apache option, DreamFactory's failed login limits apply; Apache has no request limits for these paths by default. Request limits can be added with an Apache module such as mod_qos (`QS_LocRequestLimitMatch`, `QS_SrvMaxConnPerIP`) or mod_evasive, or with a proxy in front of Apache that limits requests.
* On Windows Server (IIS), DreamFactory's failed login limits apply. IIS Dynamic IP Restrictions (the `denyByConcurrentRequests` and `denyByRequestRate` settings of the IP and Domain Restrictions role service) can add request limits per client address.

## Troubleshooting

If you get an error at some stage of the installation, fix it and run the script again. The script shows the installation steps to understand at what stage you have a problem.
For more detailed information about the installation process and errors, you can run the installer in debug mode using option 8 at the initial menu prompt. The script will save all detailed information in a log file. The log file can be found in **tmp** directory. Full path: **/tmp/dreamfactory_installer.log**

## Building the Installer

This installer was created using [Makeself](https://makeself.io/). The scripts within `dfsetup.run` can be found in the `source/` directory. To rebuild `dfsetup.run` after making changes to the source scripts, run:

```bash
./update-installers.sh
```

This script uses the included `makeself.run` to package the contents of `source/` into a new self-extracting `dfsetup.run` archive.
