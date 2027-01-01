{{-- $step: which of the steps is the current one; the error pages have none. --}}
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="utf-8">
    <title>@yield('title') - DreamFactory</title>
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="color-scheme" content="light dark">
    <link rel="icon" href="/favicon.ico" sizes="32x32">
    <link rel="icon" href="/favicon.svg" type="image/svg+xml">
    <link rel="preload" href="/fonts/Figtree/figtree-1.woff2" as="font" type="font/woff2" crossorigin>
    <link rel="stylesheet" href="/css/df-setup.css">
</head>
<body>
<header class="panel">
    <img src="/img/df-logo-white.svg" width="184" height="24" alt="DreamFactory">
    @isset($step)
        <ol class="steps">
            @foreach (['Database', 'Admin account', 'Log in'] as $i => $name)
                <li @class(['done' => $i < $step]) @if ($i === $step) aria-current="step" @endif>
                    {{ $name }}
                    <i class="lamp" data-st="{{ $i < $step ? 'ok' : ($i === $step ? ($lamp ?? '') : '') }}">@if ($i < $step)<span class="unseen">done</span>@endif</i>
                </li>
            @endforeach
        </ol>
    @endisset
</header>
<main>
    <div class="task">
        @yield('content')
    </div>
    <footer>DreamFactory {{ config('app.version') }}</footer>
</main>
@yield('script')
</body>
</html>
