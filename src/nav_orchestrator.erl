%% @doc Navigation Orchestrator - Single facade for bot management.
%%
%% Provides a high-level API for managing multiple bots in the system.
%% All external callers should interact with this module, not directly with
%% bot_manager, navigator_agent, or reservation_table.
%%
%% This orchestrator:
%% - Manages bot lifecycle (add, move, query)
%% - Hides navigator_agent implementation details
%% - Ensures consistent state across operations
%% - Provides a unified error model
%%
%% Typical workflow:
%% 1. nav_orchestrator:start() - initialize infrastructure
%% 2. nav_orchestrator:add_bot(bot_1, {0, 0}) - register a bot at a location
%% 3. nav_orchestrator:move_bot(bot_1, {5, 5}) - move bot to destination
%% 4. nav_orchestrator:get_bot_state(bot_1) - check status during/after movement
%% 5. nav_orchestrator:get_reservations() - view global reservation state

-module(nav_orchestrator).

-export([
    start/0,
    add_bot/2,
    move_bot/2,
    get_bot_state/1,
    get_reservations/0
]).

-type bot_id() :: atom().
-type coord() :: {non_neg_integer(), non_neg_integer()}.
-type path() :: [coord()].

-spec start() -> {ok, started} | {error, term()}.
-spec add_bot(bot_id(), coord()) -> {ok, added} | {error, term()}.
-spec move_bot(bot_id(), coord()) -> {ok, started, path()} | {error, term()}.
-spec get_bot_state(bot_id()) -> {ok, map()} | {error, not_found}.
-spec get_reservations() -> {ok, map()}.

%% =====================
%% Public API
%% =====================

%% @doc Initialize the navigation system.
%%
%% Starts the nav_sup supervisor, which manages reservation_table and bot_manager.
%% The supervisor ensures both services are running and handles restarts on failure.
%%
%% Safe to call multiple times; if already started, returns success.
%%
%% @returns {ok, started} on successful initialization,
%%          {error, Reason} if supervisor fails to start.
start() ->
    case start_supervisor() of
        ok -> {ok, started};
        Error -> Error
    end.

%% @doc Register a bot at a starting location.
%%
%% Creates a navigator_agent for the bot and sets its initial position.
%% The navigator will reserve the starting coordinate.
%%
%% @param BotId    Atom identifier for the bot
%% @param StartCoord Starting coordinates {X, Y}
%% @returns {ok, added} if bot registered successfully,
%%          {error, Reason} if validation fails or coordinate is reserved.
add_bot(BotId, StartCoord) ->
    bot_manager:add_bot(BotId, StartCoord).

%% @doc Move a bot to a destination.
%%
%% Uses the bot's current position as the source.
%% Bot must be added first with add_bot/2.
%%
%% @param BotId       Atom identifier for the bot
%% @param Destination Target coordinates {X, Y}
%% @returns {ok, started, Path} with the initial windowed path,
%%          {error, Reason} if bot not initialized or validation fails.
move_bot(BotId, Destination) ->
    bot_manager:move(BotId, Destination).

%% @doc Retrieve the current state of a bot.
%%
%% Returns position, phase, battery, and other internal state.
%% Useful for checking if a bot has reached its destination or
%% to monitor movement progress.
%%
%% @param BotId Bot identifier
%% @returns {ok, StateMap} containing bot's internal state,
%%          {error, not_found} if bot doesn't exist.
get_bot_state(BotId) ->
    case bot_manager:get_navigator(BotId) of
        {ok, NavPid} ->
            navigator_agent:get_state(NavPid);
        {error, not_found} ->
            {error, not_found}
    end.

%% @doc Retrieve all coordinate reservations in the system.
%%
%% Returns the global map of reserved coordinates to bot IDs.
%% Useful for debugging and visualizing the grid state.
%%
%% @returns {ok, ReservationMap} where keys are coordinates, values are bot IDs.
get_reservations() ->
    reservation_table:get_state().

%% =====================
%% Internal Helpers
%% =====================

%% @doc Start the navigation supervisor if not already running.
%% The supervisor manages reservation_table and bot_manager lifecycle.
start_supervisor() ->
    case whereis(nav_sup) of
        undefined ->
            case nav_sup:start_link() of
                {ok, _Pid} -> ok;
                {error, {already_started, _Pid}} -> ok;
                {error, Reason} -> {error, Reason}
            end;
        _Pid ->
            ok
    end.

%% @doc Check if a coordinate is reserved.
is_coordinate_reserved(Coord) ->
    reservation_table:is_reserved(Coord).

%% @doc Reserve a path for a new bot.
reserve_for_bot(BotId, Path) ->
    case reservation_table:reserve(BotId, Path) of
        {ok, reserved} -> {ok, added};
        {error, Reason} -> {error, Reason}
    end.

%% @doc Get the bot's current position from its navigator.
%% Returns error if bot doesn't exist yet.
get_bot_current_position(BotId) ->
    case bot_manager:get_navigator(BotId) of
        {ok, NavPid} ->
            case navigator_agent:get_state(NavPid) of
                {ok, State} ->
                    Position = maps:get(position, State, undefined),
                    case Position of
                        undefined -> {error, no_position};
                        Pos -> {ok, Pos}
                    end;
                {error, Reason} ->
                    {error, Reason}
            end;
        {error, not_found} ->
            {error, bot_not_found}
    end.

%% @doc Validate a coordinate.
validate_coord({X, Y}) when is_integer(X), is_integer(Y), X >= 0, Y >= 0 ->
    true;
validate_coord(_) ->
    false.
