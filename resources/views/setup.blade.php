@extends('layouts.setup', ['step' => 0, 'lamp' => $state === 'failed' ? 'bad' : ''])

@php($state = isset($error) ? 'failed' : (empty($running) ? 'ready' : 'unknown'))

@section('title', ['ready' => 'Set up the database', 'failed' => 'The database was not set up', 'unknown' => 'The setup may still be running'][$state])

@section('content')
    {{-- Without JavaScript this form is the page; with it, the setup starts by itself. --}}
    <form id="ready" method="POST" action="/setup_db" @if ($state !== 'ready') hidden @endif>
        @csrf
        <h1>Set up the database</h1>
        <button type="submit" class="button">Set up database</button>
    </form>

    <div id="running" hidden>
        <h1>Setting up the database</h1>
        <p><span id="seconds" aria-hidden="true">0 seconds</span>. Keep this page open.</p>
        <p class="unseen" role="status" id="spoken"></p>
    </div>

    <div id="failed" @if ($state !== 'failed') hidden @endif>
        <h1 tabindex="-1">The database was not set up</h1>
        <p class="said" id="message" tabindex="0">{{ $error ?? '' }}</p>
        <p>To set it up by hand, run this in the DreamFactory folder on the server:</p>
        <p><code>php artisan migrate --seed --force</code></p>
        <a class="button" href="/">Try again</a>
    </div>

    <div id="unknown" @if ($state !== 'unknown') hidden @endif>
        <h1 tabindex="-1">The setup may still be running</h1>
        <p>Wait a minute, then try again.</p>
        <a class="button" href="/">Try again</a>
    </div>
@endsection

@section('script')
    @if ($state === 'ready')
        <script>
            (function () {
                var el = function (id) { return document.getElementById(id); };
                var form = el('ready');
                var lamp = document.querySelector('[aria-current] .lamp');
                var start = Date.now();
                var clock;
                var spoken = 0;

                function show(id, light) {
                    ['ready', 'running', 'failed', 'unknown'].forEach(function (one) { el(one).hidden = one !== id; });
                    lamp.dataset.st = light;
                    var title = el(id).querySelector('h1');
                    document.title = title.textContent + ' - DreamFactory';
                    return title;
                }

                function end(id, light) {
                    clearInterval(clock);
                    show(id, light).focus();
                }

                show('running', 'busy');
                clock = setInterval(function () {
                    var seconds = Math.round((Date.now() - start) / 1000);
                    el('seconds').textContent = seconds + (seconds === 1 ? ' second' : ' seconds');
                    // Read out now and then, not every second.
                    if (seconds >= spoken + 30) {
                        spoken = seconds;
                        el('spoken').textContent = 'Still setting up the database, ' + seconds + ' seconds';
                    }
                }, 1000);

                fetch(form.action, {
                    method: 'POST',
                    body: new FormData(form),
                    headers: {'X-Requested-With': 'XMLHttpRequest', 'Accept': 'application/json'}
                }).then(function (response) {
                    return response.json();
                }).then(function (answer) {
                    if (answer.success) {
                        location.replace(answer.redirect_path);
                        return;
                    }
                    el('message').textContent = answer.message;
                    end('failed', 'bad');
                }).catch(function () {
                    // No answer, or one that is not ours: a proxy that stopped waiting, for example.
                    end('unknown', '');
                });
            })();
        </script>
    @endif
@endsection
