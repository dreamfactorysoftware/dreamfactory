@extends('layouts.setup', ['step' => 1])

@section('title', 'Create your admin account')

@section('content')
    <h1>Create your admin account</h1>

    @error('account')
        <p>That did not work. The server said:</p>
        <p class="said" tabindex="0">{{ $message }}</p>
    @enderror

    <form method="POST" action="{{ url('/setup') }}">
        @csrf
        <div class="pair">
            @include('layouts.field', ['name' => 'first_name', 'label' => 'First name', 'attributes' => 'autocomplete="given-name" maxlength="255" required'])
            @include('layouts.field', ['name' => 'last_name', 'label' => 'Last name', 'attributes' => 'autocomplete="family-name" maxlength="255" required'])
        </div>
        {{-- autocomplete="username" marks what a password manager keeps as the name for the log-in. --}}
        @include('layouts.field', ['name' => 'email', 'label' => 'Email', 'attributes' => 'type="email" autocomplete="'.($usernameLogin ? 'email' : 'username').'" maxlength="255" required'])
        @include('layouts.field', ['name' => 'phone', 'label' => 'Phone', 'attributes' => 'type="tel" autocomplete="tel" maxlength="32" required'])
        @include('layouts.field', ['name' => 'password', 'label' => 'Password', 'hint' => 'At least 16 characters', 'toggle' => true, 'attributes' => 'type="password" autocomplete="new-password" minlength="16" required'])
        @include('layouts.field', ['name' => 'password_confirmation', 'label' => 'Repeat password', 'attributes' => 'type="password" autocomplete="new-password" required'])
        <div class="pair">
            @include('layouts.field', ['name' => 'username', 'label' => $usernameLogin ? 'Username' : 'Username (optional)', 'attributes' => 'autocapitalize="none" spellcheck="false" minlength="6" maxlength="255" pattern="\S+" title="No spaces" '.($usernameLogin ? 'autocomplete="username" required' : 'autocomplete="off"')])
            @include('layouts.field', ['name' => 'name', 'label' => 'Display name (optional)', 'attributes' => 'autocomplete="off" maxlength="255"'])
        </div>
        <button type="submit" class="button">Create account</button>
    </form>
@endsection

@section('script')
    <script>
        (function () {
            var form = document.querySelector('form');
            var submit = form.querySelector('.button');
            var show = document.getElementById('show');
            var password = form.elements.password;
            var repeat = form.elements.password_confirmation;

            function say(field, text) {
                document.getElementById(field.name + '-wrong').textContent = text;
                if (text) field.setAttribute('aria-invalid', 'true');
                else field.removeAttribute('aria-invalid');
            }

            function reveal(on) {
                password.type = repeat.type = on ? 'text' : 'password';
                show.textContent = on ? 'Hide' : 'Show';
                show.setAttribute('aria-label', on ? 'Hide password' : 'Show password');
            }

            form.addEventListener('input', function (event) {
                repeat.setCustomValidity(repeat.value === password.value ? '' : 'Passwords do not match');
                say(event.target, '');
                if (event.target === password) say(repeat, '');
            });
            // Everything that is missing at once, each at its field, in place of one bubble after the other.
            form.addEventListener('invalid', function (event) {
                var field = event.target;
                var is = field.validity;
                event.preventDefault();
                say(field, is.valueMissing ? 'Required' : is.patternMismatch ? field.title : field.validationMessage);
                form.querySelector('input:invalid').focus();
            }, true);
            form.addEventListener('submit', function (event) {
                if (submit.getAttribute('aria-disabled')) {
                    event.preventDefault();
                    return;
                }
                reveal(false);
                submit.setAttribute('aria-disabled', 'true');
                submit.textContent = 'Creating account';
            });
            // Back after the account was made: the server knows where to go from here.
            window.addEventListener('pageshow', function (event) {
                if (event.persisted) location.reload();
            });

            show.hidden = false;
            show.addEventListener('click', function () { reveal(password.type === 'password'); });
            document.querySelector('.said, [aria-invalid], input:invalid').focus();
        })();
    </script>
@endsection
