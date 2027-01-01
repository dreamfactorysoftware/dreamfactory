@extends('layouts.setup')

@php($database = $exception->getPrevious() instanceof \Illuminate\Database\QueryException)

@section('title', $database ? 'The database gave an error' : 'Something went wrong')

@section('content')
    @if ($database)
        <h1>The database gave an error</h1>
        <p>Check that it is running, and the lines with DB_ in the .env file. The log on the server has the details.</p>
    @else
        <h1>Something went wrong</h1>
        <p>The log on the server has the details.</p>
    @endif
    <a class="button" href="/">Try again</a>
@endsection
