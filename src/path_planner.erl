%% @doc Path Planner - Generates paths and supports windowed planning.
%%
%% Computes a path from source to destination on a 2D grid using Manhattan distance.
%% Supports windowed planning: returns only the first N coordinates if the full path
%% is longer than the window size.
%%
%% Windows enable incremental path reservation, reducing lock contention and
%% allowing dynamic re-planning when conflicts occur.

-module(path_planner).

-export([plan/3]).

-type coord() :: {non_neg_integer(), non_neg_integer()}.
-type path() :: [coord()].

-spec plan(coord(), coord(), map()) ->
    {ok, goal, path()}
  | {ok, window, path()}
  | {error, invalid_coordinate}
  | {error, invalid_window_size}.

%% @doc Plan a path from Source to Destination.
%%
%% Computes a full path using X-first then Y movement (Manhattan).
%% If window_size option is provided and is smaller than the full path,
%% returns only the first window_size coordinates with 'window' tag.
%% If the full path fits in the window or no window specified, returns with 'goal' tag.
%%
%% @param Source     Starting coordinates {X, Y}
%% @param Destination Target coordinates {X, Y}
%% @param Opts       Map with optional window_size key and positive_integer value
%% @returns {ok, goal, Path} if full path returned,
%%          {ok, window, Path} if windowed path returned,
%%          {error, invalid_coordinate} if coordinates are invalid,
%%          {error, invalid_window_size} if window_size is invalid.
plan(Source, Destination, Opts) ->
    case validate_inputs(Source, Destination, Opts) of
        ok ->
            FullPath = build_path(Source, Destination),
            WindowSize = maps:get(window_size, Opts, length(FullPath)),
            apply_window(FullPath, WindowSize);
        {error, Reason} ->
            {error, Reason}
    end.

validate_inputs(Source, Destination, Opts) ->
    case {valid_coord(Source), valid_coord(Destination)} of
        {false, _} ->
            {error, invalid_coordinate};
        {_, false} ->
            {error, invalid_coordinate};
        {true, true} ->
            validate_window_size(Opts)
    end.

validate_window_size(Opts) ->
    WindowSize = maps:get(window_size, Opts, undefined),
    case WindowSize of
        undefined ->
            ok;
        N when is_integer(N), N > 0 ->
            ok;
        _ ->
            {error, invalid_window_size}
    end.

valid_coord({X, Y}) when is_integer(X), is_integer(Y), X >= 0, Y >= 0 ->
    true;
valid_coord(_) ->
    false.

build_path({X1, Y1}, {X2, Y2}) ->
    XPath = build_x_path(X1, X2, Y1),
    YPath = build_y_path(X2, Y1, Y2),

    %% Drop first Y coordinate to avoid duplicating {X2, Y1}
    XPath ++ tl(YPath).

build_x_path(X, X, Y) ->
    [{X, Y}];
build_x_path(X1, X2, Y) when X1 < X2 ->
    [{X, Y} || X <- lists:seq(X1, X2)];
build_x_path(X1, X2, Y) when X1 > X2 ->
    [{X, Y} || X <- lists:seq(X1, X2, -1)].

build_y_path(X, Y, Y) ->
    [{X, Y}];
build_y_path(X, Y1, Y2) when Y1 < Y2 ->
    [{X, Y} || Y <- lists:seq(Y1, Y2)];
build_y_path(X, Y1, Y2) when Y1 > Y2 ->
    [{X, Y} || Y <- lists:seq(Y1, Y2, -1)].

apply_window(Path, WindowSize) ->
    case WindowSize >= length(Path) of
        true ->
            {ok, goal, Path};
        false ->
            {ok, window, lists:sublist(Path, WindowSize)}
    end.