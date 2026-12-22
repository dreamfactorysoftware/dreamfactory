#!/bin/bash

### INSTALLER FUNCTIONS

# We will use these to run each step of the installer inside run_process which will provide us with a
# progress bar while things are going.

MONGODB_PECL_VERSION="${MONGODB_PECL_VERSION:-2.3.0}"

system_update () {
  dnf update -y
}

install_system_dependencies () {
  dnf install -y git \
  curl \
  zip \
  unzip \
  ca-certificates \
  lsof \
  libmcrypt-devel \
  readline-devel \
  libzip-devel \
  make \
  wget \
  sudo \
  procps \
  firewalld \
  cronie \
  cronie-anacron

  # Check installation status
  if (($? >= 1)); then
    echo_with_color red "\n${ERROR_STRING}" >&5
    kill $!
    exit 1
  fi
}

install_php () {
  # Install the php repository
  dnf install -y "http://rpms.remirepo.net/fedora/remi-release-${CURRENT_OS}.rpm"

  # Fedora 39+ is in the supported matrix; keep php repo setup version-driven.
  if ((CURRENT_OS >= 39)); then
    dnf config-manager --set-enabled remi -y
    dnf module reset php -y
    dnf module install php:remi-8.5 -y
  fi
  #Install PHP
  dnf install -y php-common \
    php-xml \
    php-cli \
    php-curl \
    php-mysqlnd \
    php-sqlite3 \
    php-soap \
    php-mbstring \
    php-bcmath \
    php-devel \
    php-ldap \
    php-pgsql \
    php-gd \
    php-pdo-dblib \
    php-pdo-firebird \
    php-opcache

  if (($? >= 1)); then
    echo_with_color red "\n${ERROR_STRING}" >&5
    kill $!
    exit 1
  fi
}

check_apache_installation_status () {
  ps aux | grep -v grep | grep httpd
  CHECK_APACHE_PROCESS=$?

  yum list installed | grep -E "^httpd.x86_64"
  CHECK_APACHE_INSTALLATION=$?
}

install_apache () {
  dnf install -y httpd php
  if (($? >= 1)); then
    echo_with_color red "\nCould not install Apache. Exiting." >&5
    kill $!
    exit 1
  fi
  # httpd runs PHP through PHP-FPM, which reads settings from php.ini and conf.d only
  FPM_PHP_INI="$(php -i | sed -n '/^Loaded Configuration File => /{s:^.*> ::;p;}')"
  sed -i 's/^;user_ini\.filename =$/user_ini.filename =/' "$FPM_PHP_INI"
  grep -q '^user_ini\.filename' "$FPM_PHP_INI" || echo 'user_ini.filename =' >>"$FPM_PHP_INI"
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
</VirtualHost>" >/etc/httpd/conf.d/dreamfactory.conf
}

restart_apache () {
  systemctl restart httpd.service
  systemctl enable httpd.service
  if command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
    firewall-cmd --add-service=http
  fi
}

check_nginx_installation_status () {
  ps aux | grep -v grep | grep nginx
  CHECK_NGINX_PROCESS=$?

  yum list installed | grep -E "^nginx.x86_64"
  CHECK_NGINX_INSTALLATION=$?
}

install_nginx () {
  dnf install -y php-fpm nginx
  if (($? >= 1)); then
    echo_with_color red "\nCould not install Nginx. Exiting." >&5
    kill $!
    exit 1
  fi
  # Change php fpm configuration file
  FPM_PHP_INI="$(php -i | sed -n '/^Loaded Configuration File => /{s:^.*> ::;p;}')"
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
    fastcgi_pass unix:/var/run/php-fpm/www.sock;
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
}" >/etc/nginx/conf.d/dreamfactory.conf

  #Need to remove default entry in nginx.conf
  grep default_server /etc/nginx/nginx.conf
  if (($? == 0)); then
    sed -i "s/default_server//g" /etc/nginx/nginx.conf
  fi
}

restart_nginx () {
  systemctl restart php-fpm.service nginx.service
  systemctl enable nginx.service && systemctl enable php-fpm.service
  if command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
    firewall-cmd --add-service=http
  fi
}

install_php_pear () {
  dnf install -y php-pear
  if (($? >= 1)); then
    echo_with_color red "\n${ERROR_STRING}" >&5
    kill $!
    exit 1
  fi

  pecl channel-update pecl.php.net
}

install_zip () {
  pecl install zip
  if (($? >= 1)); then
    echo_with_color red "\nZIP extension installation error." >&5
    kill $!
    exit 1
  fi
  echo "extension=zip.so" >/etc/php.d/20-zip.ini
}

install_mcrypt () {
  printf "\n" | pecl install mcrypt-1.0.9
  if (($? >= 1)); then
    echo_with_color red "\nMcrypt extension installation error." >&5
    kill $!
    exit 1
  fi
  echo "extension=mcrypt.so" >/etc/php.d/20-mcrypt.ini
  fix_php_extension_permissions mcrypt
}

install_mongodb () {
  if ! pecl list | awk 'NR > 3 {print $1}' | grep -Fxq mongodb; then
    printf "\n\n\n\n\n\n\n\n\n\n\n" | pecl install "mongodb-${MONGODB_PECL_VERSION}"
    if (($? >= 1)); then
      echo_with_color red "\nMongo DB extension installation error." >&5
      kill $!
      exit 1
    fi
  fi
  echo "extension=mongodb.so" >/etc/php.d/20-mongodb.ini
  fix_php_extension_permissions mongodb
}

install_sql_server () {
  curl https://packages.microsoft.com/config/rhel/8/prod.repo >/etc/yum.repos.d/mssql-release.repo
  dnf remove -y unixODBC-utf16 unixODBC-utf16-devel unixODBC-utf17 unixODBC-utf17-devel
  ACCEPT_EULA=Y dnf install -y msodbcsql18 mssql-tools18 unixODBC-devel
  if (($? >= 1)); then
    echo_with_color red "\nMS SQL Server extension installation error." >&5
    kill $!
    exit 1
  fi

  if ! pecl list | awk 'NR > 3 {print $1}' | grep -Fxq sqlsrv; then
    pecl install sqlsrv
    if (($? >= 1)); then
      echo_with_color red "\nMS SQL Server extension installation error." >&5
      kill $!
      exit 1
    fi
  fi
  echo "extension=sqlsrv.so" >/etc/php.d/20-sqlsrv.ini
  fix_php_extension_permissions sqlsrv
}

install_pdo_sqlsrv () {
  if ! pecl list | awk 'NR > 3 {print $1}' | grep -Fxq pdo_sqlsrv; then
    pecl install pdo_sqlsrv
    if (($? >= 1)); then
      echo_with_color red "\npdo_sqlsrv extension installation error." >&5
      kill $!
      exit 1
    fi
  fi
  echo "extension=pdo_sqlsrv.so" >/etc/php.d/20-pdo_sqlsrv.ini
  fix_php_extension_permissions pdo_sqlsrv
}

install_oracle () {
  CLIENT_VERSION=$(ls -f $DRIVERS_PATH/oracle-instantclient*-*-[12][19].*.0.0.0*.x86_64.rpm | grep -oP '([1-9]+)\.([1-9]+)' | head -n 1)
  dnf install -y libaio systemtap-sdt-devel $DRIVERS_PATH/oracle-instantclient*$CLIENT_VERSION*x86_64.rpm
  if (($? >= 1)); then
    echo_with_color red "\nOracle instant client installation error" >&5
    kill $!
    exit 1
  fi
  # For instantclient versions that start with 21.* Oracle will create an index directory without suffix
  if [[ $CLIENT_VERSION == 21* ]]; then
    CLIENT_VERSION="21"
  fi
  echo "/usr/lib/oracle/$CLIENT_VERSION/client64/lib" >/etc/ld.so.conf.d/oracle-instantclient.conf
  ldconfig
  export PHP_DTRACE=yes
  printf "\n" | pecl install oci8-3.2.1
  if (($? >= 1)); then
    echo_with_color red "\nOracle instant client installation error" >&5
    kill $!
    exit 1
  fi
  echo "extension=oci8.so" >/etc/php.d/20-oci8.ini
  ln -s /usr/lib64/libnsl.so.2.0.0 /usr/lib64/libnsl.so.1
}

install_db2 () {
  dnf install -y ksh
  chmod +x /opt/dsdriver/installDSDriver
  /usr/bin/ksh /opt/dsdriver/installDSDriver
  ln -s /opt/dsdriver/include /include
  git clone https://github.com/php/pecl-database-pdo_ibm /opt/PDO_IBM
  cd /opt/PDO_IBM/ || exit 1
  phpize
  ./configure --with-pdo-ibm=/opt/dsdriver/
  make && make install
  if (($? >= 1)); then
    echo_with_color red "\nCould not make pdo_ibm extension." >&5
    kill $!
    exit 1
  fi
  echo "extension=pdo_ibm.so" >/etc/php.d/20-pdo_ibm.ini
}

install_db2_extension () {
  printf "/opt/dsdriver/ \n" | pecl install ibm_db2
  if (($? >= 1)); then
    echo_with_color red "\nibm_db2 extension installation error." >&5
    kill $!
    exit 1
  fi
  echo "extension=ibm_db2.so" >/etc/php.d/20-ibm_db2.ini
}

install_cassandra () {
  dnf install -y gmp-devel openssl-devel libuv-devel cmake #boost cmake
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
  echo "extension=cassandra.so" >/etc/php.d/20-cassandra.ini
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

  echo "extension=igbinary.so" >/etc/php.d/20-igbinary.ini
  fix_php_extension_permissions igbinary
}

install_python2 () {
  dnf install -y python2
  wget https://bootstrap.pypa.io/pip/2.7/get-pip.py
  python2 get-pip.py
}

check_bunch_installation () {
  pip2 list | grep bunch
}

install_bunch () {
  pip2 install bunch
}

install_python3 () {
  dnf install -y python python-pip
}

check_munch_installation () {
  python3 -c 'import munch' >/dev/null 2>&1
}

install_munch () {
  dnf install -y python3-munch || python3 -m pip install --break-system-packages munch || python3 -m pip install munch
}

install_node () {
  curl -sL https://rpm.nodesource.com/setup_14.x | bash -
  dnf install -y nodejs
  if (($? >= 1)); then
    echo_with_color red "\n${ERROR_STRING}" >&5
    kill $!
    exit 1
  fi
  NODE_PATH=$(whereis node | cut -d" " -f2)
}

install_snowflake () {
  dnf update -y
  dnf install -y gcc cmake php-pdo
  git clone https://github.com/snowflakedb/pdo_snowflake.git /src/snowflake
  cd /src/snowflake
  export PHP_HOME=/usr
  /src/snowflake/scripts/build_pdo_snowflake.sh
  $PHP_HOME/bin/php -dextension=modules/pdo_snowflake.so -m | grep pdo_snowflake
  if (($? == 0)); then
    export PHP_HOME=/usr
    PHP_EXTENSION_DIR=$($PHP_HOME/bin/php -i | grep '^extension_dir' | sed 's/.*=>\(.*\).*/\1/')
    cp /src/snowflake/modules/pdo_snowflake.so $PHP_EXTENSION_DIR
    cp /src/snowflake/libsnowflakeclient/cacert.pem /etc/php.d
    if (($? >= 1)); then
      echo_with_color red "\npdo_snowflake driver installation error." >&5
      kill $!
      exit 1
    fi
    echo -e "extension=pdo_snowflake.so\n\npdo_snowflake.cacert=/etc/php.d/cacert.pem" >/etc/php.d/20-pdo_snowflake.ini
  else
    echo_with_color red "\nCould not build pdo_snowflake driver." >&5
    kill $!
    exit 1
  fi
}

install_hive_odbc () {
  dnf update -y
  dnf install -y php-odbc
  mkdir /opt/hive
  cd /opt/hive
  wget http://archive.mapr.com/tools/MapR-ODBC/MapR_Hive/MapRHive_odbc_2.6.1.1001/MapRHiveODBC-2.6.1.1001-1.x86_64.rpm
  rpm -ivh MapRHiveODBC-2.6.1.1001-1.x86_64.rpm
  test -f /opt/mapr/hiveodbc/lib/64/libmaprhiveodbc64.so
  rm MapRHiveODBC-2.6.1.1001-1.x86_64.rpm
  export HIVE_SERVER_ODBC_DRIVER_PATH=/opt/mapr/hiveodbc/lib/64/libmaprhiveodbc64.so
  HIVE_ODBC_INSTALLED=$(php -m | grep -E "^odbc" || true)
}

install_dremio_odbc () {
  dnf update -y
  dnf install -y php-odbc
  mkdir /opt/dremio
  cd /opt/dremio
  wget https://download.dremio.com/arrow-flight-sql-odbc-driver/arrow-flight-sql-odbc-driver-LATEST.x86_64.rpm
  RPM_FILE=$(ls arrow-flight-sql-odbc-driver-*.rpm)
  rpm -ivh "$RPM_FILE"
  rm -f "$RPM_FILE"
  test -f /opt/arrow-flight-sql-odbc-driver/lib64/libarrow-odbc.so.0.9.1.168
  export DREMIO_SERVER_ODBC_DRIVER_PATH=/opt/arrow-flight-sql-odbc-driver/lib64//libarrow-odbc.so.0.9.1.168
  DREMIO_ODBC_INSTALLED=$(php -m | grep -E "^odbc" || true)
}

install_databricks_odbc () {
  dnf update -y
  dnf install -y php-odbc
  mkdir /opt/databricks
  cd /opt/databricks
  wget https://databricks-bi-artifacts.s3.us-east-2.amazonaws.com/simbaspark-drivers/odbc/2.8.2/SimbaSparkODBC-2.8.2.1013-LinuxRPM-64bit.zip
  unzip -q SimbaSparkODBC-2.8.2.1013-LinuxRPM-64bit.zip
  rm -f SimbaSparkODBC-2.8.2.1013-LinuxRPM-64bit.zip
  rm -rf docs/
  rpm -ivh simbaspark-2.8.2.1013-1.x86_64.rpm
  test -f /opt/simba/spark/lib/64/libsparkodbc_sb64.so
  rm simbaspark-2.8.2.1013-1.x86_64.rpm
  export DATABRICKS_SERVER_ODBC_DRIVER_PATH=/opt/simba/spark/lib/64/libsparkodbc_sb64.so
  DATABRICKS_ODBC_INSTALLED=$(php -m | grep -E "^odbc" || true)
}

install_hana_odbc () {
  # TODO: Implement SAP HANA ODBC driver installation for Fedora
  echo_with_color red "\nSAP HANA ODBC driver installation is not yet implemented for Fedora." >&5
  kill $!
  exit 1
}

enable_opcache () {
  local opcache_module_dir
  opcache_module_dir=$(php-config --extension-dir 2>/dev/null || true)
  {
    if [[ -f "${opcache_module_dir}/opcache.so" || -f /usr/lib64/php/modules/opcache.so ]]; then
      echo 'zend_extension=opcache.so'
    fi
    echo 'opcache.enable=1'
    echo 'opcache.memory_consumption=192'
    echo 'opcache.interned_strings_buffer=16'
    echo 'opcache.max_accelerated_files=16229;'
    echo 'opcache.max_wasted_percentage=15'
    echo 'opcache.validate_timestamps=0'
  } > /etc/php.d/10-opcache.ini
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
  yum list installed | grep -E "mariadb-server.x86_64"
  CHECK_MYSQL_INSTALLATION=$?

  ps aux | grep -v grep | grep -E "^mysql"
  CHECK_MYSQL_PROCESS=$?

  lsof -i :3306 | grep LISTEN
  CHECK_MYSQL_PORT=$?
}

install_mariadb () {
  dnf install -y mariadb-server
  if (($? >= 1)); then
    echo_with_color red "\n${ERROR_STRING}" >&5
    kill $!
    exit 1
  fi

  service mariadb start
  if (($? >= 1)); then
    echo_with_color red "\nCould not start MariaDB.. Exit " >&5
    kill $!
    exit 1
  fi
  mysqladmin -u root -h localhost password "${DB_PASS}"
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
  # If Oracle is not installed, add the --ignore-platform-reqs option
  # to composer command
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

install_simba_trino_odbc () {
  if [[ -z "$SIMBA_TRINO_DRIVER_PATH" || ! -f "$SIMBA_TRINO_DRIVER_PATH" ]]; then
    echo_with_color red "Simba Trino ODBC driver file not found." >&5
    exit 1
  fi
  if [[ "$SIMBA_TRINO_DRIVER_PATH" == *.rpm ]]; then
    rpm -ivh "$SIMBA_TRINO_DRIVER_PATH"
  elif [[ "$SIMBA_TRINO_DRIVER_PATH" == *.deb ]]; then
    if command -v alien >/dev/null 2>&1; then
      alien --to-rpm "$SIMBA_TRINO_DRIVER_PATH"
      RPM_FILE=$(ls simbatrinoodbc*.rpm | head -n 1)
      if [[ -f "$RPM_FILE" ]]; then
        rpm -ivh "$RPM_FILE"
      else
        echo_with_color red "Failed to convert DEB to RPM." >&5
        exit 1
      fi
    else
      echo_with_color red "alien not installed. Cannot convert DEB to RPM." >&5
      exit 1
    fi
  else
    echo_with_color red "Unsupported file type for Simba Trino ODBC driver." >&5
    exit 1
  fi

  mkdir -p /opt/simba/trinoodbc/lib/64/
  cp "$SIMBA_TRINO_LICENSE_PATH" /opt/simba/trinoodbc/lib/64/ || echo_with_color red "Failed to copy license file." >&5

  echo_with_color green "Simba Trino ODBC driver installation complete." >&5
}
