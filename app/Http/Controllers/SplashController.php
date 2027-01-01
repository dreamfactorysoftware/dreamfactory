<?php

namespace DreamFactory\Http\Controllers;

use DreamFactory\Core\Enums\Verbs;
use DreamFactory\Core\Models\User;
use Illuminate\Contracts\Foundation\Application;
use Illuminate\Http\Request;
use Illuminate\Validation\ValidationException;

class SplashController extends Controller
{
    /**
     * Show the application splash screen to the user.
     */
    public function index()
    {
        $token = \Request::input('session_token');
        $param = '';
        if (! empty($token)) {
            $param = '?session_token='.$token;
        }

        return redirect(config('df.landing_page', '/test_rest.html').$param);
    }

    public function createFirstUser(Request $request)
    {
        if (! User::adminExists()) {
            $typed = [];
            if ($request->method() === Verbs::POST) {
                $typed = $request->only(['first_name', 'last_name', 'email', 'phone', 'username', 'name']);
            } elseif (\Cache::get('setup_db', false)) {
                return redirect()->to('/setup_db');
            }
            $page = view('firstUser', [
                'typed' => $typed,
                'usernameLogin' => strtolower(config('df.login_attribute', 'email')) === 'username',
            ]);

            if ($request->method() === Verbs::GET) {
                return $page;
            } elseif ($request->method() === Verbs::POST) {
                try {
                    // An account always has a display name; the form does not insist on one.
                    $typed['name'] = $request->input('name')
                        ?: trim($request->input('first_name').' '.$request->input('last_name'));
                    User::createFirstAdmin($typed + $request->only(['password', 'password_confirmation']));

                    // Clear all caches
                    \Cache::flush();
                    \Artisan::call('config:clear');
                    \Artisan::call('route:clear');

                    return redirect()->to('/');
                } catch (ValidationException $e) {
                    return $page->withErrors($e->errors());
                } catch (\Exception $e) {
                    \Log::error('Error creating first admin: '.$e->getMessage());

                    return $page->withErrors(['account' => $e->getMessage()]);
                }
            }
        }

        return redirect()->to('/');
    }

    /**
     * Sets up db by running migration and seeder.
     *
     * @return \Illuminate\Http\RedirectResponse
     */
    public function setupDb()
    {
        if (\Cache::get('setup_db', false)) {
            $request = \Request::instance();
            $method = $request->method();

            if ($method === Verbs::GET) {
                return view('setup', ['running' => \Cache::has('setup_db_running')]);
            } elseif ($method === Verbs::POST) {
                // One request does the work. Should it end without a word, another one may start after ten minutes.
                if (! \Cache::add('setup_db_running', true, 600)) {
                    return view('setup', ['running' => true]);
                }

                try {
                    if (! file_exists(base_path('.env'))) {
                        copy(base_path('.env-dist'), base_path('.env'));
                    }

                    if (empty(env('APP_KEY'))) {
                        \Artisan::call('key:generate');
                    }

                    \Artisan::call('migrate', ['--force' => true]);
                    \Artisan::call('db:seed', ['--force' => true]);

                    // Until here every visit leads to the setup, also when some of the tables exist by now.
                    \Cache::forget('setup_db');

                    if ($request->ajax()) {
                        return json_encode(['success' => true, 'redirect_path' => '/setup']);
                    } else {
                        return redirect()->to('/setup');
                    }
                } catch (\Throwable $e) {
                    if ($request->ajax()) {
                        return json_encode(['success' => false, 'message' => $e->getMessage()]);
                    } else {
                        return view('setup', ['error' => $e->getMessage()]);
                    }
                } finally {
                    \Cache::forget('setup_db_running');
                }
            }
        }

        return redirect()->to('/');
    }
}
