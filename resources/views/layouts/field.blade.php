{{-- A field with its name above it and what is wrong with it below. $attributes is HTML from the page, never from a request. --}}
<div class="field">
    <label for="{{ $name }}">{{ $label }}</label>
    @isset($hint)
        <span class="hint" id="{{ $name }}-hint">{{ $hint }}</span>
    @endisset
    <input id="{{ $name }}" name="{{ $name }}" value="{{ $typed[$name] ?? '' }}" {!! $attributes !!}
           aria-describedby="{{ isset($hint) ? $name.'-hint ' : '' }}{{ $name }}-wrong" @if ($errors->has($name)) aria-invalid="true" @endif>
    @isset($toggle)
        <button type="button" class="show" id="show" aria-label="Show password" hidden>Show</button>
    @endisset
    <p class="wrong" id="{{ $name }}-wrong">{{ implode(' ', $errors->get($name)) }}</p>
</div>
