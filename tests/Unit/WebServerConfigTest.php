<?php

namespace Tests\Unit;

use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;
use SimpleXMLElement;

/**
 * public/index.php is the only PHP script the shipped Apache (.htaccess) and
 * IIS (web.config) rules let run; other PHP files and dotfiles (except
 * .well-known) are handed to the front controller.
 * PHP-FPM behind the shipped nginx configs and installers takes its settings
 * from php.ini and conf.d only, not from per-directory .user.ini files.
 * The installers' and sample nginx configs limit sign-in and password requests,
 * and the requests with HTTP Basic credentials in progress, per client address.
 */
class WebServerConfigTest extends TestCase
{
    private static function repoFile(string $name): string
    {
        $file = dirname(__DIR__, 2).'/'.$name;
        self::assertFileExists($file);

        return (string) file_get_contents($file);
    }

    private static function publicFile(string $name): string
    {
        return self::repoFile('public/'.$name);
    }

    /**
     * The RewriteCond/RewriteRule directives of public/.htaccess, in order.
     *
     * @return list<array{0: string, 1: list<string>}> [directive, arguments]
     */
    private static function htaccessDirectives(): array
    {
        preg_match_all('/^\s*(RewriteCond|RewriteRule)\s+(.+)$/m', self::publicFile('.htaccess'), $m, PREG_SET_ORDER);

        return array_map(fn ($d) => [$d[1], preg_split('/\s+/', trim($d[2]))], $m);
    }

    private static function regex(string $pattern, bool $ignoreCase = false): string
    {
        return '#'.str_replace('#', '\#', $pattern).'#'.($ignoreCase ? 'i' : '');
    }

    /** [path relative to public/, is a PHP script name other than the front controller] */
    public static function scriptPaths(): array
    {
        return [
            'front controller' => ['index.php', false],
            'front controller path info' => ['index.php/api/v2/system/environment', false],
            'file service path ending in .php' => ['index.php/api/v2/files/app.php', false],
            'other script' => ['x.php', true],
            'other script, upper case' => ['X.PHP', true],
            'script in a subdirectory' => ['sub/y.php', true],
            'index.php in a subdirectory' => ['sub/index.php', true],
            'phtml' => ['p.phtml', true],
            'phar' => ['p.phar', true],
            'versioned extension' => ['q.php5', true],
        ];
    }

    /** [path relative to public/, goes to the front controller] */
    public static function dotPaths(): array
    {
        return [
            'dotfile' => ['.env', true],
            'dotfile in a subdirectory' => ['dreamfactory/.gitignore', true],
            'dot directory' => ['.git/config', true],
            'file service dot path' => ['api/v2/files/.config/app.ini', true],
            'well-known file' => ['.well-known/acme-challenge/token', false],
            'well-known route' => ['.well-known/oauth-protected-resource/mcp/svc', false],
            'nested well-known route' => ['mcp/svc/.well-known/oauth-authorization-server', false],
            'front controller path info' => ['index.php/api/v2/files/.config/app.ini', false],
            'static asset' => ['dreamfactory/dist/main.js', false],
            'dotted file name' => ['img/logo.v2.png', false],
        ];
    }

    #[DataProvider('scriptPaths')]
    public function test_htaccess_sends_other_scripts_to_front_controller(string $path, bool $expected): void
    {
        $d = self::htaccessDirectives();
        $i = array_search(['RewriteCond', ['%{REQUEST_FILENAME}', '-f']], $d, true);
        $this->assertIsInt($i, 'existing file condition');
        [$extType, [, $extPattern, $extFlags]] = $d[$i - 1];
        [$ruleType, [$rulePattern, $target, $ruleFlags]] = $d[$i + 1];
        $this->assertSame(['RewriteCond', '[NC]', 'RewriteRule', 'index.php', '[L]'], [$extType, $extFlags, $ruleType, $target, $ruleFlags]);
        $this->assertStringStartsWith('!', $rulePattern);

        // Apache maps index.php/... to the index.php file plus PATH_INFO.
        $file = str_starts_with($path, 'index.php/') ? 'index.php' : $path;
        $isScript = (bool) preg_match(self::regex($extPattern, true), $file);
        $ruleApplies = ! preg_match(self::regex(substr($rulePattern, 1)), $path);

        $this->assertSame($expected, $isScript && $ruleApplies);
    }

    #[DataProvider('dotPaths')]
    public function test_htaccess_sends_dotfiles_to_front_controller(string $path, bool $expected): void
    {
        $rules = array_values(array_filter(
            self::htaccessDirectives(),
            fn ($d) => $d[0] === 'RewriteRule' && str_contains($d[1][0], 'well-known')
        ));
        $this->assertCount(1, $rules);
        [, [$pattern, $target, $flags]] = $rules[0];
        $this->assertSame(['index.php', '[L]'], [$target, $flags]);

        $this->assertSame($expected, (bool) preg_match(self::regex($pattern), $path));
    }

    private static function webConfigRule(string $name): SimpleXMLElement
    {
        $xml = new SimpleXMLElement(self::publicFile('web.config'));
        $names = array_map('strval', $xml->xpath('//rewrite/rules/rule/@name'));
        self::assertLessThan(array_search('Imported Rule 2', $names, true), array_search($name, $names, true));
        $rule = $xml->xpath('//rewrite/rules/rule[@name="'.$name.'"]')[0];
        self::assertSame('true', (string) $rule['stopProcessing']);
        self::assertSame('Rewrite', (string) $rule->action['type']);
        self::assertSame('index.php', (string) $rule->action['url']);

        return $rule;
    }

    #[DataProvider('scriptPaths')]
    public function test_web_config_sends_other_scripts_to_front_controller(string $path, bool $expected): void
    {
        $rule = self::webConfigRule('Front controller only');
        $this->assertSame('IsFile', (string) $rule->conditions->add['matchType']);

        // IsFile: a PATH_INFO style URL (index.php/...) is not a file.
        $isFile = ! str_contains($path, '.php/');
        $ignoreCase = (string) $rule->match['ignoreCase'] === 'true';
        $matches = (bool) preg_match(self::regex((string) $rule->match['url'], $ignoreCase), $path);

        $this->assertSame($expected, $isFile && $matches);
    }

    #[DataProvider('dotPaths')]
    public function test_web_config_sends_dotfiles_to_front_controller(string $path, bool $expected): void
    {
        $rule = self::webConfigRule('Dotfiles to front controller');

        $this->assertSame($expected, (bool) preg_match(self::regex((string) $rule->match['url']), $path));
    }

    /**
     * [URL path relative to public/, physical path keeps the trailing separator,
     * goes to the front controller]. The IIS rule must work whether or not
     * {REQUEST_FILENAME} of a folder URL ends with a separator.
     */
    public static function folderPaths(): array
    {
        $cases = [];
        foreach ([true, false] as $slash) {
            $suffix = $slash ? '' : ', no trailing separator';
            $cases += [
                'folder with an index.php'.$suffix => ['sub/', $slash, true],
                'nested folder with an index.php'.$suffix => ['sub/deeper/', $slash, true],
                'root'.$suffix => ['', $slash, false],
                'folder with an index.html'.$suffix => ['dist/', $slash, false],
                'folder without a trailing slash'.$suffix => ['sub', $slash, false],
                'route ending in a slash'.$suffix => ['api/v2/files/sub/', $slash, false],
                'front controller path info'.$suffix => ['index.php/', $slash, false],
            ];
        }

        return $cases;
    }

    #[DataProvider('folderPaths')]
    public function test_web_config_sends_folder_index_scripts_to_front_controller(string $path, bool $slash, bool $expected): void
    {
        $rule = self::webConfigRule('Folder index to front controller');
        $this->assertSame('MatchAny', (string) $rule->conditions['logicalGrouping']);

        // Files under public/ (mapped to /site/) for the IsFile checks.
        $files = ['/site/index.php', '/site/sub/index.php', '/site/sub/deeper/index.php', '/site/dist/index.html'];
        $requestFilename = rtrim("/site/$path", '/').($slash && str_ends_with($path, '/') ? '/' : '');

        $isFile = false;
        foreach ($rule->conditions->add as $condition) {
            $this->assertSame('IsFile', (string) $condition['matchType']);
            $input = str_replace(['{REQUEST_FILENAME}', '\\'], [$requestFilename, '/'], (string) $condition['input']);
            $isFile = $isFile || in_array(preg_replace('#/+#', '/', $input), $files, true);
        }
        $matches = (bool) preg_match(self::regex((string) $rule->match['url']), $path);

        $this->assertSame($expected, $matches && $isFile);
    }

    /** Shipped nginx configs that hand requests to PHP-FPM, relative to the repository root. */
    public static function fastCgiConfigs(): array
    {
        return [
            'ubuntu installer' => ['installers/source/ubuntu.sh'],
            'debian installer' => ['installers/source/debian.sh'],
            'centos installer' => ['installers/source/centos.sh'],
            'fedora installer' => ['installers/source/fedora.sh'],
            'buildpack' => ['.bp-config/nginx/conf.d/dreamfactory.conf'],
            'sample locations' => ['server/config/nginx/etc/nginx/df-locations.conf'],
        ];
    }

    #[DataProvider('fastCgiConfigs')]
    public function test_nginx_configs_do_not_read_per_directory_ini_files(string $file): void
    {
        // The installers write their nginx config from a double-quoted bash string
        // (escaped quotes, ${VAR} expansions).
        $config = preg_replace('/\$\{\w+\}/', 'VAR', str_replace('\\"', '"', self::repoFile($file)));
        preg_match_all('/location\s[^{]*\{(?:[^{}]*)\}/', $config, $locations);
        $fastCgi = array_values(array_filter($locations[0], fn ($l) => str_contains($l, 'fastcgi_pass ')));

        $this->assertCount(substr_count($config, 'fastcgi_pass '), $fastCgi);
        $this->assertNotEmpty($fastCgi);
        foreach ($fastCgi as $location) {
            $this->assertStringContainsString('fastcgi_param PHP_ADMIN_VALUE "user_ini.filename=";', $location);
        }
    }

    /** [installer, shell functions that set up PHP-FPM] */
    public static function installers(): array
    {
        return [
            'ubuntu' => ['ubuntu', ['install_nginx']],
            'debian' => ['debian', ['install_nginx']],
            // httpd on RHEL-family systems runs PHP through PHP-FPM as well.
            'centos' => ['centos', ['install_nginx', 'install_apache']],
            'fedora' => ['fedora', ['install_nginx', 'install_apache']],
        ];
    }

    #[DataProvider('installers')]
    public function test_installers_turn_off_per_directory_ini_files(string $os, array $functions): void
    {
        $script = self::repoFile("installers/source/$os.sh");
        foreach ($functions as $function) {
            $this->assertSame(1, preg_match('/^'.$function.' \(\) \{\n(.*?)^\}$/ms', $script, $body), $function);
            $body = $body[1];

            // The php.ini edit uncomments the stock "disable" line and only that line.
            $this->assertSame(1, preg_match("~^  sed -i 's/(\\^;user_ini[^/]*)/([^/]*)/' \"\\\$FPM_PHP_INI\"$~m", $body, $sed), $function);
            $edit = fn (string $line) => preg_replace('/'.$sed[1].'/', $sed[2], $line);
            $this->assertSame('user_ini.filename =', $edit(';user_ini.filename ='));
            $this->assertSame(';user_ini.filename = ".user.ini"', $edit(';user_ini.filename = ".user.ini"'));

            // php.ini files without that line get it appended.
            $this->assertStringContainsString("grep -q '^user_ini\\.filename' \"\$FPM_PHP_INI\" || echo 'user_ini.filename =' >>\"\$FPM_PHP_INI\"", $body, $function);
            $this->assertSame(['user_ini.filename' => ''], parse_ini_string($sed[2]));
        }
    }

    public function test_php_ini_samples_turn_off_per_directory_ini_files(): void
    {
        $ini = parse_ini_string(self::repoFile('server/config/php/etc/php5/mods-available/dreamfactory.ini'));
        $this->assertSame('', $ini['user_ini.filename']);

        $this->assertMatchesRegularExpression('/^user_ini\.filename =$/m', self::repoFile('installers/install-dreamfactory-win.ps1'));
    }

    /** nginx configs with the sign-in request limits: [files that together make up the http and server config] */
    public static function loginLimitConfigs(): array
    {
        return [
            'ubuntu installer' => [['installers/source/ubuntu.sh']],
            'debian installer' => [['installers/source/debian.sh']],
            'centos installer' => [['installers/source/centos.sh']],
            'fedora installer' => [['installers/source/fedora.sh']],
            'sample' => [['server/config/nginx/etc/nginx/conf.d/dreamfactory.http.conf', 'server/config/nginx/etc/nginx/df-locations.conf']],
        ];
    }

    /** nginx config text as nginx reads it (installers write it from a double-quoted bash string). */
    private static function nginxConfig(array $files): string
    {
        $config = implode("\n", array_map(fn ($f) => self::repoFile($f), $files));

        return preg_replace('/\$\{\w+\}/', 'VAR', str_replace(['\\"', '\\$'], ['"', '$'], $config));
    }

    /** [method, URI as nginx normalizes it ($uri), counted by the sign-in request limits] */
    public static function loginRequests(): array
    {
        return [
            'user sign-in' => ['POST', '/api/v2/user/session', true],
            'admin sign-in' => ['POST', '/api/v2/system/admin/session', true],
            'user password' => ['POST', '/api/v2/user/password', true],
            'admin password' => ['POST', '/api/v2/system/admin/password', true],
            'user password with PUT' => ['PUT', '/api/v2/user/password', true],
            'admin password with PATCH' => ['PATCH', '/api/v2/system/admin/password', true],
            'registration' => ['POST', '/api/v2/user/register', true],
            'registration with PUT' => ['PUT', '/api/v2/user/register', true],
            'profile change' => ['POST', '/api/v2/user/profile', true],
            'admin profile change with PUT' => ['PUT', '/api/v2/system/admin/profile', true],
            'other API prefix' => ['POST', '/rest/v2/user/session', true],
            'empty API prefix' => ['POST', '/v2/system/admin/session', true],
            'trailing slash' => ['POST', '/api/v2/user/session/', true],
            'no API version' => ['POST', '/api/user/session', true],
            'other API version' => ['POST', '/api/v2.0/system/admin/session', true],
            'front controller path' => ['POST', '/index.php/api/v2/user/session', true],
            'service name in upper case' => ['POST', '/api/v2/USER/session', true],
            'MCP sign-in form' => ['POST', '/mcp/my_mcp/login', true],
            'AAuth sign-in page' => ['POST', '/aauth/interact', true],
            'AAuth grants page' => ['POST', '/aauth/grants', true],
            'session check' => ['GET', '/api/v2/user/session', false],
            'token refresh' => ['PUT', '/api/v2/system/admin/session', false],
            'session with PATCH' => ['PATCH', '/api/v2/user/session', false],
            'sign-out' => ['DELETE', '/api/v2/user/session', false],
            'password page' => ['GET', '/api/v2/user/password', false],
            'profile read' => ['GET', '/api/v2/user/profile', false],
            'other API' => ['POST', '/api/v2/system/environment', false],
            'table named session' => ['POST', '/api/v2/db/_table/session', false],
            'similar resource name' => ['POST', '/api/v2/user/sessions', false],
            'file path ending in user/session' => ['POST', '/api/v2/files/user/session', false],
            'file path ending in user/password' => ['PUT', '/api/v2/files/user/password', false],
            'file path without API version' => ['POST', '/api/files/user/session', false],
            'MCP request' => ['POST', '/mcp/my_mcp', false],
            'MCP token' => ['POST', '/mcp/my_mcp/token', false],
            'AAuth token' => ['POST', '/aauth/token', false],
        ];
    }

    #[DataProvider('loginLimitConfigs')]
    public function test_nginx_configs_limit_sign_in_requests(array $files): void
    {
        $config = self::nginxConfig($files);

        $this->assertSame(1, preg_match('/^\s*map "\$request_method \$uri" \$df_login_client \{\n(.*?)\n\s*\}/ms', $config, $map));
        $this->assertSame(1, preg_match('/^\s*default "";$/m', $map[1]));
        preg_match_all('/^\s*"~\*(.+)" \$binary_remote_addr;$/m', $map[1], $patterns);
        $this->assertCount(4, $patterns[1]);
        foreach (self::loginRequests() as $name => [$method, $uri, $counted]) {
            $matches = array_filter($patterns[1], fn ($p) => 1 === preg_match(self::regex($p, true), "$method $uri"));
            $this->assertSame($counted, [] !== $matches, $name);
        }

        // Requests with HTTP Basic credentials count toward the concurrency limit on any path, not toward the rate.
        $this->assertSame(1, preg_match('/^\s*map \$http_authorization \$df_login_conn_client \{\n(.*?)\n\s*\}/ms', $config, $basic));
        $this->assertMatchesRegularExpression('/^\s*default \$df_login_client;$/m', $basic[1]);
        $this->assertSame(1, preg_match_all('/^\s*"~\*(.+)" \$binary_remote_addr;$/m', $basic[1], $basicPatterns));
        foreach (['Basic bG9hZDpwdw==' => true, 'basic bG9hZDpwdw==' => true, 'Bearer eyJ0eXAi' => false, 'Basicx' => false] as $header => $counted) {
            $this->assertSame($counted, 1 === preg_match(self::regex($basicPatterns[1][0], true), $header), $header);
        }
        $this->assertMatchesRegularExpression('/^\s*limit_req_zone\s+\$df_login_client zone=df_login_rate:10m rate=10r\/s;$/m', $config);
        $this->assertMatchesRegularExpression('/^\s*limit_conn_zone\s+\$df_login_conn_client zone=df_login_conn:10m;$/m', $config);
        $this->assertMatchesRegularExpression('/^\s*limit_req zone=df_login_rate burst=20 nodelay;$/m', $config);
        $this->assertMatchesRegularExpression('/^\s*limit_conn df_login_conn 10;$/m', $config);
        $this->assertStringNotContainsString('mylimit', $config);

        // Requests over a limit are answered by the named location with 429; the 599 status is only used
        // inside nginx, so 429 responses from DreamFactory itself pass through unchanged.
        $this->assertMatchesRegularExpression('/^\s*limit_req_status 599;$/m', $config);
        $this->assertMatchesRegularExpression('/^\s*limit_conn_status 599;$/m', $config);
        $this->assertMatchesRegularExpression('/^\s*error_page 599 = @df_login_limited;$/m', $config);
        $this->assertSame(1, preg_match('/location @df_login_limited \{\n(.*?)\n\s*\}/s', $config, $limited));
        $this->assertStringContainsString('default_type application/json;', $limited[1]);
        $this->assertMatchesRegularExpression('/add_header Retry-After [1-9][0-9]* always;/', $limited[1]);
        $this->assertSame(1, preg_match("/return 429 '([^']+)';/", $limited[1], $body));
        $error = json_decode($body[1], true, 512, JSON_THROW_ON_ERROR)['error'];
        $this->assertSame(429, $error['code']);
        $this->assertSame(429, $error['status_code']);
        $this->assertStringStartsWith('Too many sign-in or password requests', $error['message']);

        // PHP gets the connecting address whatever set_real_ip_from lines are added.
        preg_match_all('/location\s[^{]*\{(?:[^{}]*)\}/', $config, $locations);
        $php = array_filter($locations[0], fn ($l) => str_contains($l, 'fastcgi_pass '));
        $this->assertNotEmpty($php);
        foreach ($php as $location) {
            $this->assertStringContainsString('fastcgi_param REMOTE_ADDR $realip_remote_addr;', $location);
            $this->assertStringContainsString('fastcgi_param REMOTE_PORT $realip_remote_port;', $location);
            $this->assertGreaterThan(strpos($location, 'include fastcgi_params;'), strpos($location, 'fastcgi_param REMOTE_ADDR'));
        }
        $this->assertDoesNotMatchRegularExpression('/^\s*set_real_ip_from/m', $config);
    }
}
