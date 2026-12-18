#!/bin/bash

### INSTALLER FUNCTIONS

# We will use these to run each step of the installer inside run_process which will provide us with a
# progress bar while things are going.

SQLSRV_PECL_VERSION="${SQLSRV_PECL_VERSION:-5.13.1}"
MONGODB_PECL_VERSION="${MONGODB_PECL_VERSION:-2.3.0}"

system_update () {
  apt-get update
}

install_system_dependencies () {
  if [[ ! -f "/etc/localtime" ]]; then
  echo -e "13\n33" | apt-get install -y tzdata
  fi

  apt-get install -y git \
    curl \
    zip \
    unzip \
    ca-certificates \
    apt-transport-https \
    software-properties-common \
    lsof \
    libmcrypt-dev \
    libreadline-dev \
    wget \
    sudo \
    jq

  # Check installation status
  if (($? >= 1)); then
    echo_with_color red "\n${ERROR_STRING}" >&5
    kill $!
    exit 1
  fi
}

install_php () {
  PHP_VERSION=$(php --version 2>/dev/null | head -n 1 | cut -d " " -f 2 | cut -c 1,3)
  CRYPT=0

  if [[ $PHP_VERSION =~ ^-?[0-9]+$ ]]; then
    if ((PHP_VERSION == 85)); then
      PHP_VERSION=php8.5
      MCRYPT=1
    else
      PHP_VERSION=${DEFAULT_PHP_VERSION}
    fi
  else
    PHP_VERSION=${DEFAULT_PHP_VERSION}
  fi

  PHP_VERSION_INDEX=$(echo $PHP_VERSION | cut -c 4-6)

  # Install the php repository
  add-apt-repository ppa:ondrej/php -y

  # Update the system
  apt-get update

  apt-get install -y ${PHP_VERSION}-common \
    ${PHP_VERSION}-xml \
    ${PHP_VERSION}-cli \
    ${PHP_VERSION}-curl \
    ${PHP_VERSION}-mysqlnd \
    ${PHP_VERSION}-sqlite \
    ${PHP_VERSION}-soap \
    ${PHP_VERSION}-mbstring \
    ${PHP_VERSION}-zip \
    ${PHP_VERSION}-bcmath \
    ${PHP_VERSION}-dev \
    ${PHP_VERSION}-ldap \
    ${PHP_VERSION}-pgsql \
    ${PHP_VERSION}-interbase \
    ${PHP_VERSION}-gd \
    ${PHP_VERSION}-sybase

  if (($? >= 1)); then
    echo_with_color red "\n${ERROR_STRING}" >&5
    kill $!
    exit 1
  fi
}

check_apache_installation_status() {
  ps aux | grep -v grep | grep apache2
  CHECK_APACHE_PROCESS=$?

  dpkg -l | grep apache2 | cut -d " " -f 3 | grep -E "apache2$"
  CHECK_APACHE_INSTALLATION=$?
}

install_apache () {
  apt-get -qq install -y apache2 libapache2-mod-${PHP_VERSION}
  if (($? >= 1)); then
    echo_with_color red "\nCould not install Apache. Exiting." >&5
    kill $!
    exit 1
  fi
  a2enmod rewrite
  echo "extension=pdo_sqlsrv.so" >>"/etc/php/${PHP_VERSION_INDEX}/apache2/conf.d/30-pdo_sqlsrv.ini"
  echo "extension=sqlsrv.so" >>"/etc/php/${PHP_VERSION_INDEX}/apache2/conf.d/20-sqlsrv.ini"
  # Create apache2 site entry
  echo "
<VirtualHost *:80>
    DocumentRoot /opt/dreamfactory/public
    <Directory /opt/dreamfactory/public>
        AddOutputFilterByType DEFLATE text/plain text/css application/json application/javascript text/xml application/xml application/xml+rss text/javascript
        Options -Indexes +FollowSymLinks -MultiViews
        AllowOverride All
        AllowOverride None
        Require all granted
        RewriteEngine on
        RewriteBase /
        # index.php is the only PHP script that runs. Other PHP files and
        # dotfiles (except .well-known) are not run or sent from disk; like any
        # other route those paths go to the front controller.
        RewriteCond %{REQUEST_FILENAME} \.(php[0-9]*|phtml|phar|pht|phps)\$ [NC]
        RewriteCond %{REQUEST_FILENAME} -f
        RewriteRule !^index\.php(/|\$) /index.php [L]
        RewriteRule ^(?!index\.php/)(.*/)?\.(?!well-known/) /index.php [L]
        RewriteCond %{REQUEST_FILENAME} !-f
        RewriteCond %{REQUEST_FILENAME} !-d
        RewriteRule ^.*$ /index.php [L]
        <LimitExcept GET HEAD PUT DELETE PATCH POST>
            Allow from all
        </LimitExcept>
        <Files web.config>
          Require all denied
        </Files>
    </Directory>
</VirtualHost>" >/etc/apache2/sites-available/000-default.conf
}

restart_apache () {
  service apache2 restart
}

check_nginx_installation_status () {
   ps aux | grep -v grep | grep nginx
  CHECK_NGINX_PROCESS=$?

  dpkg -l | grep nginx | cut -d " " -f 3 | grep -E "nginx$"
  CHECK_NGINX_INSTALLATION=$?
}

install_nginx () {
  apt-get install -y nginx ${PHP_VERSION}-fpm
  if (($? >= 1)); then
    echo_with_color red "\nCould not install Nginx. Exiting." >&5
    kill $!
    exit 1
  fi
   # Change php fpm configuration file
  FPM_PHP_INI="$(php -i | sed -n '/^Loaded Configuration File => /{s:^.*> ::;p;}' | sed 's/cli/fpm/')"
  sed -i 's/\;cgi\.fix\_pathinfo\=1/cgi\.fix\_pathinfo\=0/' "$FPM_PHP_INI"
  # PHP-FPM reads settings from php.ini and conf.d only, not from per-directory .user.ini files
  sed -i 's/^;user_ini\.filename =$/user_ini.filename =/' "$FPM_PHP_INI"
  grep -q '^user_ini\.filename' "$FPM_PHP_INI" || echo 'user_ini.filename =' >>"$FPM_PHP_INI"

  # Create nginx site entry
  echo "
# Sign-in and password requests are limited per client address: POST requests to
# user/session and system/admin/session, POST, PUT and PATCH requests to
# user/password, system/admin/password, user/profile, system/admin/profile and
# user/register under the API prefix (/api, or another single path segment set
# with DF_API_ROUTE_PREFIX; any API version, also through /index.php), and POST
# requests to /mcp/<service>/login, /aauth/interact and /aauth/grants. No other
# request is counted. Requests with HTTP Basic credentials, which DreamFactory
# checks like a sign-in on any API path, count toward the concurrency limit as
# well. Each client address may send 10 such requests per second, bursts of 20
# more, and 10 at the same time; change the values here and in the server block
# below.
map \"\$request_method \$uri\" \$df_login_client {
  default \"\";
  \"~*^POST (/index\.php)?(/[^/]+)?/(v[0-9.]+/)?(user|system/admin)/session(/.*)?\$\" \$binary_remote_addr;
  \"~*^(POST|PUT|PATCH) (/index\.php)?(/[^/]+)?/(v[0-9.]+/)?(user|system/admin)/(password|profile|register)(/.*)?\$\" \$binary_remote_addr;
  \"~*^POST (/index\.php)?/mcp/[^/]+/login/?\$\" \$binary_remote_addr;
  \"~*^POST (/index\.php)?/aauth/(interact|grants)(/.*)?\$\" \$binary_remote_addr;
}
map \$http_authorization \$df_login_conn_client {
  default \$df_login_client;
  \"~*^basic \" \$binary_remote_addr;
}
limit_req_zone \$df_login_client zone=df_login_rate:10m rate=10r/s;
limit_conn_zone \$df_login_conn_client zone=df_login_conn:10m;
server {

  listen 80 default_server;
  listen [::]:80 default_server ipv6only=on;
  root /opt/dreamfactory/public;
  index index.php index.html index.htm;
  add_header X-Frame-Options \"SAMEORIGIN\";
  add_header X-XSS-Protection \"1; mode=block\";
  gzip on;
  gzip_disable \"msie6\";
  gzip_vary on;
  gzip_proxied any;
  gzip_comp_level 6;
  gzip_buffers 16 8k;
  gzip_http_version 1.1;
  gzip_types text/plain text/css application/json application/javascript text/xml application/xml application/xml+rss text/javascript;
  # Sign-in request limits (see the map above). Requests over a limit get a 429
  # JSON error from nginx and never reach PHP; DreamFactory's own failed login
  # limits (DF_LOGIN_* in .env) apply to the requests that pass. Comment out the
  # limit_req or limit_conn line to turn that limit off.
  limit_req zone=df_login_rate burst=20 nodelay;
  limit_conn df_login_conn 10;
  limit_req_status 599;
  limit_conn_status 599;
  limit_req_log_level warn;
  limit_conn_log_level warn;
  error_page 599 = @df_login_limited;
  # Behind a reverse proxy, load balancer or CDN, uncomment these lines with one
  # set_real_ip_from line per proxy address or range, and list the same entries in
  # DF_LOGIN_TRUSTED_PROXIES in .env, so both limits count each client by the
  # address in X-Forwarded-For. PHP still gets the connecting address.
  #real_ip_header X-Forwarded-For;
  #real_ip_recursive on;
  #set_real_ip_from 10.0.0.5;
  location @df_login_limited {
    default_type application/json;
    add_header Retry-After 1 always;
    return 429 '{\"error\":{\"code\":429,\"context\":null,\"message\":\"Too many sign-in or password requests from this address. Please wait a moment and try again.\",\"status_code\":429}}';
  }
  location / {

    try_files \$uri \$uri/ /index.php?\$args;
  }

  error_page 404 /404.html;
  error_page 500 502 503 504 /50x.html;

  location = /50x.html {

    root /usr/share/nginx/html;
  }
  # index.php is the front controller and the only script passed to PHP-FPM.
  location ~ ^/index\.php(/|\$) {
    fastcgi_split_path_info ^(/index\.php)(/.*)\$;
    fastcgi_pass unix:/var/run/php/${PHP_VERSION}-fpm.sock;
    fastcgi_index index.php;
    fastcgi_param SCRIPT_FILENAME \$document_root\$fastcgi_script_name;
    include fastcgi_params;
    # PHP settings come from php.ini and conf.d only (no per-directory .user.ini files).
    fastcgi_param PHP_ADMIN_VALUE \"user_ini.filename=\";
    # The connecting address, also with set_real_ip_from lines; DreamFactory
    # reads X-Forwarded-For itself (DF_LOGIN_TRUSTED_PROXIES).
    fastcgi_param REMOTE_ADDR \$realip_remote_addr;
    fastcgi_param REMOTE_PORT \$realip_remote_port;
  }
  # Other PHP file names are never run or sent as files; like any other route
  # they go to the front controller (e.g. file service paths ending in .php).
  location ~* \.(php\d*|phtml|phar|pht|phps)\$ {
    rewrite ^ /index.php last;
  }
  location ~ /\.ht {
    deny all;
  }
  location ~ /web.config {
    deny all;
  }
  # Dotfiles (except .well-known) are not served from disk either.
  location ~ /\.(?!well-known/) {
    rewrite ^ /index.php last;
  }
}" >/etc/nginx/sites-available/default
}

restart_nginx () {
  service ${PHP_VERSION}-fpm restart && service nginx restart
}

install_php_pear () {
  apt-get install -y php-pear

  if (($? >= 1)); then
    echo_with_color red "\n${ERROR_STRING}" >&5
    exit 1
  fi

  pecl channel-update pecl.php.net
}

install_mcrypt () {
  if [[ $MCRYPT == 0 ]]; then
    printf "\n" | pecl install mcrypt-1.0.9
    if (($? >= 1)); then
      echo_with_color red "\nMcrypt extension installation error." >&5
      return 1
    fi
    echo "extension=mcrypt.so" >"/etc/php/${PHP_VERSION_INDEX}/mods-available/mcrypt.ini"
    phpenmod -s ALL mcrypt
    fix_php_extension_permissions mcrypt
  else
    apt-get install ${PHP_VERSION}-mcrypt
    fix_php_extension_permissions mcrypt
  fi
}

install_mongodb () {
  if ! pecl list | awk 'NR > 3 {print $1}' | grep -Fxq mongodb; then
    printf "\n\n\n\n\n\n\n\n\n\n\n" | pecl install "mongodb-${MONGODB_PECL_VERSION}"
    if (($? >= 1)); then
      echo_with_color red "\nMongo DB extension installation error." >&5
      return 1
    fi
  fi
  echo "extension=mongodb.so" >"/etc/php/${PHP_VERSION_INDEX}/mods-available/mongodb.ini"
  phpenmod -s ALL mongodb
  fix_php_extension_permissions mongodb
}

install_sql_server () {
  local microsoft_repo_deb="/tmp/packages-microsoft-prod.deb"
  rm -f /etc/apt/sources.list.d/mssql-release.list /usr/share/keyrings/microsoft-archive-keyring.gpg "$microsoft_repo_deb"
  curl -fsSL "https://packages.microsoft.com/config/ubuntu/${CURRENT_OS}.04/packages-microsoft-prod.deb" -o "$microsoft_repo_deb"
  dpkg -i "$microsoft_repo_deb"
  apt-get update
  ACCEPT_EULA=Y DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends unixodbc-dev msodbcsql18 mssql-tools18

  if ! pecl list | awk 'NR > 3 {print $1}' | grep -Fxq sqlsrv; then
    pecl install "sqlsrv-${SQLSRV_PECL_VERSION}"
    if (($? >= 1)); then
      echo_with_color red "\nMS SQL Server extension installation error." >&5
      exit 1
    fi
  fi
  echo "extension=sqlsrv.so" >"/etc/php/${PHP_VERSION_INDEX}/mods-available/sqlsrv.ini"
  phpenmod -s ALL sqlsrv
  fix_php_extension_permissions sqlsrv
}

install_pdo_sqlsrv () {
  if ! pecl list | awk 'NR > 3 {print $1}' | grep -Fxq pdo_sqlsrv; then
    pecl install "pdo_sqlsrv-${SQLSRV_PECL_VERSION}"
    if (($? >= 1)); then
      echo_with_color red "\npdo_sqlsrv extension installation error." >&5
      kill $!
      exit 1
    fi
  fi
  echo "extension=pdo_sqlsrv.so" >"/etc/php/${PHP_VERSION_INDEX}/mods-available/pdo_sqlsrv.ini"
  phpenmod -s ALL pdo_sqlsrv
  fix_php_extension_permissions pdo_sqlsrv
}

install_oracle () {
  apt install -y libaio1
  CLIENT_VERSION=$(ls -f $DRIVERS_PATH/instantclient-basic-linux.x64-[12][19].*.0.0.0dbru.zip | grep -oP '([1-9]+)\.([1-9]+)' | head -n 1)
  CLIENT_VERSION=$(echo "$CLIENT_VERSION" | tr . _)
  echo "/opt/oracle/instantclient_$CLIENT_VERSION" >/etc/ld.so.conf.d/oracle-instantclient.conf
  printf "instantclient,/opt/oracle/instantclient_$CLIENT_VERSION\n" | pecl install oci8-3.2.1
  ldconfig
  if (($? >= 1)); then
    echo_with_color red "\nOracle instant client installation error" >&5
    kill $!
    exit 1
  fi
  echo "extension=oci8.so" >"/etc/php/${PHP_VERSION_INDEX}/mods-available/oci8.ini"
  phpenmod -s ALL oci8
}

install_simba_trino_odbc () {
  if [[ -z "$SIMBA_TRINO_DRIVER_PATH" || ! -f "$SIMBA_TRINO_DRIVER_PATH" ]]; then
    echo_with_color red "Simba Trino ODBC driver file not found." >&5
    exit 1
  fi
  if [[ "$SIMBA_TRINO_DRIVER_PATH" == *.deb ]]; then
    dpkg -i "$SIMBA_TRINO_DRIVER_PATH"
  elif [[ "$SIMBA_TRINO_DRIVER_PATH" == *.rpm ]]; then
    apt-get install -y alien
    alien --to-deb "$SIMBA_TRINO_DRIVER_PATH"
    DEB_FILE=$(ls simbatrinoodbc*.deb | head -n 1)
    echo_with_color yellow $DEB_FILE
    if [[ -f "$DEB_FILE" ]]; then
      dpkg -i "$DEB_FILE"
    else
      echo_with_color red "Failed to convert RPM to DEB." >&5
      exit 1
    fi
  else
    echo_with_color red "Unsupported file type for Simba Trino ODBC driver." >&5
    exit 1
  fi
  # Optionally verify installation (adjust path as needed)
  echo_with_color blue "Verifying Simba Trino ODBC driver installation..." >&5
  test -f /opt/simba/trinoodbc/lib/64/libtrinoodbc_sb64.so
  if (($? >= 1)); then
    echo_with_color red "Simba Trino ODBC driver installation error." >&5
    exit 1
  fi
  export SIMBA_TRINO_ODBC_DRIVER_PATH=/opt/simba/trinoodbc/lib/64/libtrinoodbc_sb64.so

  cp "$SIMBA_TRINO_LICENSE_PATH" /opt/simba/trinoodbc/lib/64/ || {
    echo_with_color red "Failed to copy SimbaTrinoODBCDriver.lic to /opt/simba/trinoodbc/lib/64/." >&5
    exit 1
  }
  echo_with_color green "SimbaTrinoODBCDriver.lic successfully copied to /opt/simba/trinoodbc/lib/64/." >&5
}

install_db2 () {
  apt install -y ksh
  chmod +x /opt/dsdriver/installDSDriver
  /usr/bin/ksh /opt/dsdriver/installDSDriver
  ln -s /opt/dsdriver/include /include
  git clone https://github.com/php/pecl-database-pdo_ibm /opt/PDO_IBM
  cd /opt/PDO_IBM/ || exit 1
  phpize
  ./configure --with-pdo-ibm=/opt/dsdriver
  make && make install
  if (($? >= 1)); then
    echo_with_color red "\nCould not make pdo_ibm extension." >&5
    kill $!
    exit 1
  fi
  echo "extension=pdo_ibm.so" >"/etc/php/${PHP_VERSION_INDEX}/mods-available/pdo_ibm.ini"
  phpenmod -s ALL pdo_ibm
}

install_db2_extension () {
  printf "/opt/dsdriver/ \n" | pecl install ibm_db2
  if (($? >= 1)); then
    echo_with_color red "\nibm_db2 extension installation error." >&5
    kill $!
    exit 1
  fi
  echo "extension=ibm_db2.so" >"/etc/php/${PHP_VERSION_INDEX}/mods-available/ibm_db2.ini"
  phpenmod -s ALL ibm_db2
}

install_cassandra () {
  apt-get install -y cmake libgmp-dev libpcre3-dev libssl-dev libuv1-dev libz-dev
  wget -c -P /opt/DataStax https://github.com/datastax/cpp-driver/archive/refs/tags/2.16.2.tar.gz
  cd /opt/DataStax
  tar -xf 2.16.2.tar.gz
  rm 2.16.2.tar.gz
  cd cpp-driver-2.16.2
  mkdir build && cd "$_"
  cmake ..
  make && make install
  if (($? >= 1)); then
    echo_with_color red "\ncassandra extension installation error." >&5
    kill $!
    exit 1
  fi

  # Currently, we are using a specific version of the repository that is still functional, as 
  # the recent efforts to enhance the installation process do not work properly. 
  git clone --branch v1.3.x https://github.com/nano-interactive/ext-cassandra.git /opt/DataStax/ext-cassandra
  cd /opt/DataStax/ext-cassandra
  git checkout 1cf12c5ce49ed43a2c449bee4b7b23ce02a37bf0
  cd ./ext
  phpize
  cd ..
  mkdir build && cd "$_"
  ../ext/configure
  make && make install
  if (($? >= 1)); then
    echo_with_color red "\ncassandra extension installation error." >&5
    kill $!
    exit 1
  fi
  echo "extension=cassandra.so" | tee "/etc/php/${PHP_VERSION_INDEX}/mods-available/cassandra.ini" &&\
  phpenmod -s ALL cassandra
}

install_igbinary () {
  if ! pecl list | awk 'NR > 3 {print $1}' | grep -Fxq igbinary; then
    pecl install igbinary
    if (($? >= 1)); then
      echo_with_color red "\nigbinary extension installation error." >&5
      kill $!
      exit 1
    fi
  fi

  echo "extension=igbinary.so" >"/etc/php/${PHP_VERSION_INDEX}/mods-available/igbinary.ini"
  phpenmod -s ALL igbinary
  fix_php_extension_permissions igbinary
}

install_python2 () {
    sudo add-apt-repository -y ppa:deadsnakes/ppa
    sudo apt update
    sudo apt install -y python2.7

    curl https://bootstrap.pypa.io/pip/2.7/get-pip.py --output get-pip.py
    python2.7 get-pip.py
    rm -f get-pip.py
}

check_bunch_installation () {
    python2.7 -m pip list | grep bunch || echo "Bunch not installed"
}

install_bunch () {
    python2.7 -m pip install bunch
}

install_python3 () {
  apt install -y python3 python3-pip
}

check_munch_installation () {
  python3 -c 'import munch' >/dev/null 2>&1
}

install_munch () {
  apt install -y python3-munch
}

install_node () {
  # Node 20.x LTS — required by the df-mcp daemon (18+); the old 14.x is long EOL.
  curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
  apt-get install -y nodejs
  if (($? >= 1)); then
    echo_with_color red "\n${ERROR_STRING}" >&5
    kill $!
    exit 1
  fi
  NODE_PATH=$(whereis node | cut -d" " -f2)
}

install_snowflake_apache () {
  apt-get update
  apt-get install -y --no-install-recommends --allow-unauthenticated gcc cmake ${PHP_VERSION}-pdo ${PHP_VERSION}-dev
  git clone https://github.com/snowflakedb/pdo_snowflake.git /src/snowflake
  cd /src/snowflake
  export PHP_HOME=/usr
  /src/snowflake/scripts/build_pdo_snowflake.sh
  $PHP_HOME/bin/php -dextension=modules/pdo_snowflake.so -m | grep pdo_snowflake
  if (($? == 0)); then
    export PHP_HOME=/usr
    PHP_EXTENSION_DIR=$($PHP_HOME/bin/php -i | grep '^extension_dir' | sed 's/.*=>\(.*\).*/\1/')
    cp /src/snowflake/modules/pdo_snowflake.so $PHP_EXTENSION_DIR
    cp /src/snowflake/libsnowflakeclient/cacert.pem /etc/php/${PHP_VERSION_INDEX}/apache2/conf.d
    if (($? >= 1)); then
      echo_with_color red "\npdo_snowflake driver installation error." >&5
      kill $!
      exit 1
    fi
    echo -e "extension=pdo_snowflake.so\n\npdo_snowflake.cacert=/etc/php/${PHP_VERSION_INDEX}/apache2/conf.d/cacert.pem" >/etc/php/${PHP_VERSION_INDEX}/apache2/conf.d/20-pdo_snowflake.ini
  else
    echo_with_color red "\nCould not build pdo_snowflake driver." >&5
    kill $!
    exit 1
  fi
}

install_snowflake_nginx () {
  apt-get update
  apt-get install -y --no-install-recommends --allow-unauthenticated gcc cmake ${PHP_VERSION}-pdo ${PHP_VERSION}-dev
  git clone https://github.com/snowflakedb/pdo_snowflake.git /src/snowflake
  cd /src/snowflake
  export PHP_HOME=/usr
  /src/snowflake/scripts/build_pdo_snowflake.sh
  $PHP_HOME/bin/php -dextension=modules/pdo_snowflake.so -m | grep pdo_snowflake
  if (($? == 0)); then
    export PHP_HOME=/usr
    PHP_EXTENSION_DIR=$($PHP_HOME/bin/php -i | grep '^extension_dir' | sed 's/.*=>\(.*\).*/\1/')
    cp /src/snowflake/modules/pdo_snowflake.so $PHP_EXTENSION_DIR
    cp /src/snowflake/libsnowflakeclient/cacert.pem /etc/php/${PHP_VERSION_INDEX}/fpm/conf.d
    if (($? >= 1)); then
      echo_with_color red "\npdo_snowflake driver installation error." >&5
      kill $!
      exit 1
    fi
    echo -e "extension=pdo_snowflake.so\n\npdo_snowflake.cacert=/etc/php/${PHP_VERSION_INDEX}/fpm/conf.d/cacert.pem" >/etc/php/${PHP_VERSION_INDEX}/fpm/conf.d/20-pdo_snowflake.ini
  else
    echo_with_color red "\nCould not build pdo_snowflake driver." >&5
    kill $!
    exit 1
  fi
}

install_hive_odbc () {
  apt-get update
  apt-get install -y --no-install-recommends --allow-unauthenticated ${PHP_VERSION}-odbc
  mkdir /opt/hive
  cd /opt/hive
  curl --fail -O https://odbc-drivers.s3.amazonaws.com/apache-hive/maprhiveodbc_2.6.1.1001-2_amd64.deb
  dpkg -i maprhiveodbc_2.6.1.1001-2_amd64.deb
  test -f /opt/mapr/hiveodbc/lib/64/libmaprhiveodbc64.so
  rm maprhiveodbc_2.6.1.1001-2_amd64.deb
  export HIVE_SERVER_ODBC_DRIVER_PATH=/opt/mapr/hiveodbc/lib/64/libmaprhiveodbc64.so
  HIVE_ODBC_INSTALLED=$(php -m | grep -E "^odbc" || true)
}

install_dremio_odbc () {
  apt-get update
  apt-get install -y --no-install-recommends --allow-unauthenticated ${PHP_VERSION}-odbc alien
  cd /opt
  echo_with_color blue "Downloading Dremio driver..." >&5
  curl -v -L --fail -O https://download.dremio.com/arrow-flight-sql-odbc-driver/arrow-flight-sql-odbc-driver-LATEST.x86_64.rpm
  alien --to-deb arrow-flight-sql-odbc-driver-LATEST.x86_64.rpm
  dpkg -i arrow-flight-sql-odbc-driver_*.deb
  rm -rf arrow-flight-sql-odbc-driver-LATEST.x86_64.rpm arrow-flight-sql-odbc-driver_*.deb
  echo_with_color blue "Verifying installation..." >&5
  test -f /opt/arrow-flight-sql-odbc-driver/lib64/libarrow-odbc.so.0.9.5.470
  if (($? >= 1)); then
    echo_with_color red "\nDremio ODBC driver installation error." >&5
    kill $!
    exit 1
  fi
  export DREMIO_SERVER_ODBC_DRIVER_PATH=/opt/arrow-flight-sql-odbc-driver/lib64/libarrow-odbc.so.0.9.5.470
  DREMIO_ODBC_INSTALLED=$(php -m | grep -E "^odbc" || true)
}

install_databricks_odbc () {
  apt-get update
  apt-get install -y --no-install-recommends --allow-unauthenticated ${PHP_VERSION}-odbc
  cd /opt
  curl --fail -O https://databricks-bi-artifacts.s3.us-east-2.amazonaws.com/simbaspark-drivers/odbc/2.8.2/SimbaSparkODBC-2.8.2.1013-Debian-64bit.zip
  unzip -q SimbaSparkODBC-2.8.2.1013-Debian-64bit.zip
  echo_with_color blue "Installing Databricks driver..." >&5
  dpkg -i simbaspark_2.8.2.1013-2_amd64.deb
  rm -rf SimbaSparkODBC-2.8.2.1013-Debian-64bit.zip docs/ simbaspark_2.8.2.1013-2_amd64.deb
  echo_with_color blue "Verifying installation..." >&5
  test -f /opt/simba/spark/lib/64/libsparkodbc_sb64.so
  if (($? >= 1)); then
    echo_with_color red "\nDatabricks ODBC driver installation error." >&5
    kill $!
    exit 1
  fi
  export DATABRICKS_SERVER_ODBC_DRIVER_PATH=/opt/simba/spark/lib/64/libsparkodbc_sb64.so
  DATABRICKS_ODBC_INSTALLED=$(php -m | grep -E "^odbc" || true)
}

install_hana_odbc () {
  apt-get update
  apt-get install -y --no-install-recommends --allow-unauthenticated ${PHP_VERSION}-odbc
  mkdir -p /opt/hana/lib
  cd /opt/hana/lib
  echo_with_color blue "Downloading SAP HANA client library..." >&5
  curl -L "https://odbc-drivers.s3.us-east-1.amazonaws.com/sap-hana/libodbcHDB.so" -o libodbcHDB.so
  if (($? >= 1)); then
    echo_with_color red "\nFailed to download SAP HANA client library." >&5
    kill $!
    exit 1
  fi
  echo "/opt/hana/lib" > /etc/ld.so.conf.d/sap.conf
  ldconfig
  echo_with_color blue "Verifying installation..." >&5
  test -f /opt/hana/lib/libodbcHDB.so
  if (($? >= 1)); then
    echo_with_color red "\nSAP HANA ODBC driver installation error." >&5
    kill $!
    exit 1
  fi
  export HANA_SERVER_ODBC_DRIVER_PATH=/opt/hana/lib/libodbcHDB.so
  HANA_ODBC_INSTALLED=$(php -m | grep -E "^odbc")
}

enable_opcache () {
  {
    echo 'zend_extension=opcache.so'
    echo 'opcache.enable=1'
    echo 'opcache.memory_consumption=192'
    echo 'opcache.interned_strings_buffer=16'
    echo 'opcache.max_accelerated_files=16229;'
    echo 'opcache.max_wasted_percentage=15'
    echo 'opcache.validate_timestamps=0'
    echo 'opcache.jit_buffer_size=64M'
    echo 'opcache.jit=tracing'
  } > /etc/php/${PHP_VERSION_INDEX}/mods-available/opcache.ini
}

install_composer () {
  curl -sS https://getcomposer.org/installer -o /tmp/composer-setup.php
  php /tmp/composer-setup.php --install-dir=/usr/local/bin --filename=composer
  if (($? >= 1)); then
    echo_with_color red "\n${ERROR_STRING}" >&5
    kill $!
    exit 1
  fi
}

check_mysql_exists () {
  dpkg -l | grep mysql | cut -d " " -f 3 | grep -E "^mysql" | grep -E -v "^mysql-client" | grep -v "mysql-common"
  CHECK_MYSQL_INSTALLATION=$?

  ps aux | grep -v grep | grep -E "^mysql"
  CHECK_MYSQL_PROCESS=$?

  lsof -i :3306 | grep LISTEN
  CHECK_MYSQL_PORT=$?
}

install_mariadb () {
  apt-get install -y mariadb-server
  if (($? >= 1)); then
    echo_with_color red "\n${ERROR_STRING}" >&5
    kill $!
    exit 1
  fi

  service mariadb start
  if (($? >= 1)); then
    service mysql start
    if (($? >= 1)); then
      echo_with_color red "\nCould not start MariaDB.. Exit " >&5
      kill $!
      exit 1
    fi
  fi
}


add_mariadb_repo () {
  if ((CURRENT_OS >= 24)); then
    # Ubuntu 24.04 ships MariaDB 10.11 in the distro repositories. Avoid adding
    # external repo lines that add-apt-repository cannot parse on Noble.
    return 0
  fi

  apt-key adv --recv-keys --keyserver hkp://keyserver.ubuntu.com:80 0xF1656F24C74CD1D8
  if ((CURRENT_OS == 22)); then
    add-apt-repository -y 'deb [arch=amd64,arm64,ppc64el] http://nyc2.mirrors.digitalocean.com/mariadb/repo/10.11.1/ubuntu jammy main'
  fi
}

clone_dreamfactory_repository () {
  mkdir -p /opt/dreamfactory
  if [[ -z "${DREAMFACTORY_VERSION_TAG}" ]]; then
    git clone -b master --single-branch https://github.com/dreamfactorysoftware/dreamfactory.git /opt/dreamfactory
  else
    git clone -b "${DREAMFACTORY_VERSION_TAG}" --single-branch https://github.com/dreamfactorysoftware/dreamfactory.git /opt/dreamfactory
  fi
  if (($? >= 1)); then
    echo_with_color red "\nCould not clone DreamFactory repository. Exiting. " >&5
    kill $!
    exit 1
  fi
  DF_CLEAN_INSTALLATION=TRUE
}

run_composer_install () {
  # When optional connector extensions (oci8, ibm_db2, cassandra, etc.) are not
  # installed, add --ignore-platform-reqs so commercial/gold composer sets that
  # bundle those connectors still install. Matches debian/centos/fedora.
  if [[ $ORACLE == TRUE ]]; then
    if [[ $CURRENT_USER == "root" ]]; then
      sudo -u "$CURRENT_USER" COMPOSER_ALLOW_SUPERUSER=1 bash -c "composer install --no-dev"
    else
      sudo -u "$CURRENT_USER" bash -c "composer install --no-dev"
    fi
  else
    if [[ $CURRENT_USER == "root" ]]; then
      sudo -u "$CURRENT_USER" COMPOSER_ALLOW_SUPERUSER=1 bash -c "composer install --no-dev --ignore-platform-reqs"
    else
      sudo -u "$CURRENT_USER" bash -c "composer install --no-dev --ignore-platform-reqs"
    fi
  fi
}

run_commercial_upgrade () {
  echo_with_color magenta "\nEnter absolute path to license files, complete with trailing slash: [/]" >&5
  read -r LICENSE_PATH

  if [[ -z $LICENSE_PATH ]]; then
    LICENSE_PATH="."
  fi

  ls $LICENSE_PATH/composer.{json,lock,json-dist}

  if (($? >= 1)); then
    echo_with_color red "\nLicenses not found. Exiting!\n" >&5
    kill $!
    exit 1
  fi

  cp $LICENSE_PATH/composer.{json,lock,json-dist} /opt/dreamfactory/
  echo_with_color green "\nLicense files installed. \n" >&5
  echo_with_color green "Upgrading DreamFactory to %s...\n" "$latest_tag" >&5
}

run_open_source_upgrade () {
  # pull the latest tag from the repo
  git pull origin "$latest_tag"
}

run_artisan_commands () {
  bash -c "php artisan migrate --seed"
  bash -c "php artisan optimize:clear"
}

upgrade_dreamfactory () {
  # Define constants
  DF_FOLDER="/opt/dreamfactory"  # DF folder

  # Go to the DF folder
  cd "$DF_FOLDER" || exit

  folder_info=$(ls -ld "$DF_FOLDER")

  # Extract the owner and group using text processing
  owner=$(echo "$folder_info" | awk '{print $3}')
  group=$(echo "$folder_info" | awk '{print $4}')

  # Go to the DF folder
  cd "$DF_FOLDER" || exit

  # Check for the latest tag on the DF git repo
  latest_tag=$(git ls-remote --tags origin | grep -Eo 'refs/tags/[0-9]+\.[0-9]+\.[0-9]+$' | sort -r | head -n 1 | cut -d "/" -f 3)

  # Get the current version of the installed DF instance
  # read the app.php file in the config folder and get the version
  current_version=$(grep -Eo 'version.*[0-9]+\.[0-9]+\.[0-9]+' config/app.php | cut -d "'" -f 3)

  # Check if the current version is less then 5.0.0
  if dpkg --compare-versions "$current_version" lt-nl "5.0.0"; then
    echo_with_color red "DreamFactory version is less than 5.0.0. Please upgrade to v5 first or contact DreamFactory support." >&5
    kill $!
    exit 1
  fi

  # Compare the current version with the latest tag
  if dpkg --compare-versions "$current_version" eq "$latest_tag"; then
    echo_with_color red "DreamFactory is already up to date." >&5
    kill $!
    exit 1
  fi

  # Check if the current version is greater than the latest tag (this should not happen but we check anyway)
  if dpkg --compare-versions "$current_version" gt "$latest_tag"; then
    echo_with_color red "Installed DreamFactory version is greater than the published version. Please contact DreamFactory support." >&5
    kill $!
    exit 1
  fi

  # Check if there are uncommitted changes and ignore the public folder
  if ! git diff --quiet HEAD -- "$DESTINATION_FOLDER"; then
      echo_with_color red "There are uncommitted changes in the repository. Please clean the installation folder before upgrading." >&5
      kill $!
      exit 1
  fi

  #  Ask if the DF instance is commercial or not
  echo_with_color magenta "Is this a commercial DreamFactory instance? [Yy/Nn]\n" >&5
  read -r LICENSE_FILE_ANSWER

  if [[ -z $LICENSE_FILE_ANSWER ]]; then
    LICENSE_FILE_ANSWER=N
  fi

  if [[ $LICENSE_FILE_ANSWER =~ ^[Yy]$ ]]; then
    echo_with_color blue "  Upgrading commercial version\n" >&5
    run_commercial_upgrade
  else
    echo_with_color blue "  Upgrading open source version\n" >&5
    run_open_source_upgrade
  fi

  # install the composer files
  echo_with_color blue "   Updating DreamFactory\n" >&5
  run_composer_install

  # Call artisan commands
  echo_with_color blue "   Running artisan commands\n" >&5
  run_artisan_commands

  # Change ownership to current user
  chown -R $owner:$group /opt/dreamfactory
}
