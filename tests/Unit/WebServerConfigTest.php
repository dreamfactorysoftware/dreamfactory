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
}
