<?php

namespace Tests\Feature;

use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\ViewErrorBag;
use PHPUnit\Framework\Attributes\DataProvider;
use RuntimeException;
use Symfony\Component\HttpKernel\Exception\HttpException;
use Tests\TestCase;

/**
 * The pages of a new installation: the database, the first account, and what is shown when something fails.
 */
class SetupPagesTest extends TestCase
{
    private const ACCOUNT = [
        'first_name' => 'Ada',
        'last_name' => 'Whitfield',
        'email' => 'not an address',
        'phone' => '555 0100',
        'username' => 'ada',
        'name' => '',
        'password' => 'too short',
        'password_confirmation' => 'something else',
    ];

    protected function setUp(): void
    {
        parent::setUp();

        config(['app.key' => 'base64:'.base64_encode(random_bytes(32)), 'cache.default' => 'array']);
        Cache::put('admin_exists', false);
    }

    public static function views(): array
    {
        return array_map(
            fn ($view) => [$view],
            ['setup', 'firstUser', 'errors.403', 'errors.419', 'errors.500', 'errors.503']
        );
    }

    #[DataProvider('views')]
    public function test_everything_a_page_loads_is_served_by_this_server(string $view): void
    {
        $html = view($view, [
            'typed' => [],
            'usernameLogin' => false,
            'errors' => new ViewErrorBag,
            'exception' => new HttpException(500),
        ])->render();

        preg_match_all('/<(?:link|script|img)\b[^>]*?\b(?:href|src)="([^"]*)"/', $html, $loads);
        $this->assertNotEmpty($loads[1]);
        preg_match_all('/url\(\'([^\']*)\'\)/', file_get_contents(public_path('css/df-setup.css')), $fonts);
        $this->assertNotEmpty($fonts[1]);

        foreach ([...$loads[1], ...array_map(fn ($font) => '/css/'.$font, $fonts[1])] as $file) {
            $this->assertStringStartsNotWith('//', $file);
            $this->assertFileExists(public_path($file));
        }
    }

    public function test_database_page_has_a_form_for_browsers_without_javascript(): void
    {
        Cache::put('setup_db', true);

        $this->get('/setup_db')
            ->assertOk()
            ->assertSee('<form id="ready" method="POST" action="/setup_db" >', false);
    }

    public function test_finished_setup_leads_to_the_account(): void
    {
        Artisan::shouldReceive('call')->atLeast()->twice()->andReturn(0);

        Cache::put('setup_db', true);
        $answer = $this->post('/setup_db', [], ['X-Requested-With' => 'XMLHttpRequest']);
        $this->assertSame(['success' => true, 'redirect_path' => '/setup'], json_decode($answer->getContent(), true));

        $this->get('/setup')->assertOk()->assertSee('name="first_name"', false);
    }

    public function test_failed_setup_shows_the_reason_as_text_and_is_offered_again(): void
    {
        Artisan::shouldReceive('call')->andThrow(new RuntimeException('no <b>access</b>'));

        Cache::put('setup_db', true);
        $this->post('/setup_db')
            ->assertOk()
            ->assertSee('no <b>access</b>')
            ->assertDontSee('no <b>access</b>', false)
            ->assertDontSee('<script', false);

        $this->get('/setup')->assertRedirect('/setup_db');

        $answer = $this->post('/setup_db', [], ['X-Requested-With' => 'XMLHttpRequest']);
        $this->assertSame(['success' => false, 'message' => 'no <b>access</b>'], json_decode($answer->getContent(), true));
    }

    public function test_running_setup_is_not_started_twice_nor_taken_for_finished(): void
    {
        Artisan::shouldReceive('call')->never();

        Cache::put('setup_db', true);
        Cache::put('setup_db_running', true);

        $this->get('/setup')->assertRedirect('/setup_db');
        foreach ([$this->get('/setup_db'), $this->post('/setup_db')] as $page) {
            $page->assertOk()
                ->assertSee('<title>The setup may still be running', false)
                ->assertDontSee('<script', false);
        }
    }

    public function test_account_form_says_everything_that_is_wrong_and_keeps_what_was_typed(): void
    {
        $page = $this->post('/setup', self::ACCOUNT)->assertOk();

        foreach (['email', 'username', 'password'] as $field) {
            $page->assertSeeInOrder(['id="'.$field.'-wrong">The '.$field, '</p>'], false);
        }
        foreach (['first_name', 'last_name', 'email', 'phone', 'username'] as $field) {
            $page->assertSee('name="'.$field.'" value="'.self::ACCOUNT[$field].'"', false);
        }
        $page->assertDontSee(self::ACCOUNT['password'])->assertDontSee(self::ACCOUNT['password_confirmation']);
    }

    public function test_display_name_may_be_left_out(): void
    {
        $this->post('/setup', self::ACCOUNT)->assertSee('id="name-wrong"></p>', false);
    }

    public function test_username_is_asked_for_where_it_is_used_to_log_in(): void
    {
        $this->get('/setup')->assertSee('Username (optional)');

        config(['df.login_attribute' => 'username']);
        $this->get('/setup')->assertDontSee('Username (optional)')->assertSee('autocomplete="username" required', false);
    }
}
