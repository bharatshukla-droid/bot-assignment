%% @doc Navigator Agent - Controls individual bot movement.
%%
%% Each navigator_agent process manages the lifecycle of one bot:
%% planning windowed paths, reserving coordinates, and simulating movement.
%%
%% State includes:
%% - bot_id: identifier of the bot
%% - phase: one of waiting, planning, moving, completed, error
%% - position: current coordinates or undefined
%% - destination: target coordinates
%% - battery: remaining battery (default 100)
%% - path: current reserved path window
%% - current_index: position within the path
%%
%% Movement occurs in windowed steps. After each window is completed,
%% the navigator automatically replans the next window.

-module(navigator_agent).

-behaviour(gen_server).

-export([
    start_link/1,
    set_initial_position/2,
    get_current_position/1,
    goto/3,
    get_state/1,
    stop/1
]).

-export([
    init/1,
    handle_call/3,
    handle_cast/2,
    handle_info/2,
    terminate/2,
    code_change/3
]).

-define(DEFAULT_BATTERY, 100).
-define(MIN_BATTERY_FOR_MOVE, 10).
-define(DEFAULT_WINDOW_SIZE, 3).
-define(STEP_DELAY_MS, 1000).

-type bot_id() :: atom().
-type coord() :: {non_neg_integer(), non_neg_integer()}.
-type path() :: [coord()].
-type phase() :: waiting | planning | moving | completed | error.
-type state() :: #{
    bot_id => bot_id(),
    phase => phase(),
    position => coord() | undefined,
    destination => coord() | undefined,
    path => path(),
    battery => non_neg_integer(),
    current_index => non_neg_integer()
}.

-spec start_link(bot_id()) -> {ok, pid()} | {error, invalid_bot_id}.
-spec set_initial_position(pid(), coord()) -> ok | {error, term()}.
-spec get_current_position(pid()) -> {ok, coord()} | {error, term()}.
-spec goto(pid(), coord(), coord()) -> {ok, started, path()} | {error, term()}.
-spec get_state(pid()) -> {ok, state()}.
-spec stop(pid()) -> ok.

%% =====================
%% Public API
%% =====================

%% @doc Start a navigator agent for a bot.
%%
%% Initializes the navigator in 'waiting' phase with default battery and no path.
%% BotId must be an atom and not 'undefined'.
%%
%% @param BotId Atom identifier for the bot
%% @returns {ok, Pid} if navigator starts, {error, invalid_bot_id} otherwise.
start_link(BotId) ->
    case valid_bot_id(BotId) of
        true ->
            gen_server:start_link(?MODULE, BotId, []);
        false ->
            {error, invalid_bot_id}
    end.

%% @doc Set the initial position for a bot.
%%
%% Reserves the coordinate and sets the bot's position.
%% Should only be called once after navigator creation.
%%
%% @param Pid   Navigator process identifier
%% @param Coord Initial coordinates {X, Y}
%% @returns ok if position set successfully, {error, Reason} otherwise.
set_initial_position(Pid, Coord) ->
    gen_server:call(Pid, {set_initial_position, Coord}).

%% @doc Get the bot's current position.
%%
%% @param Pid Navigator process identifier
%% @returns {ok, Coord} with current position, {error, no_position} if not set.
get_current_position(Pid) ->
    gen_server:call(Pid, get_current_position).

%% @doc Command a bot to move from Source to Destination.
%%
%% Validates the request, plans a path, reserves coordinates atomically,
%% and begins step-by-step movement.
%% If movement is already in progress or battery is low, returns error.
%%
%% @param Pid         Navigator process identifier
%% @param Source      Starting coordinates {X, Y}
%% @param Destination Target coordinates {X, Y}
%% @returns {ok, started, Path} with initial windowed path if successful,
%%          {error, Reason} if validation or reservation fails.
goto(Pid, Source, Destination) ->
    gen_server:call(Pid, {goto, Source, Destination}).

%% @doc Retrieve the full internal state of a navigator.
%%
%% Used for inspection and debugging.
%% State includes position, battery, phase, current path window, etc.
%%
%% @param Pid Navigator process identifier
%% @returns {ok, StateMap} where StateMap contains all navigator state.
get_state(Pid) ->
    gen_server:call(Pid, get_state).

%% @doc Stop a navigator agent.
%%
%% The bot's current movement stops; coordinates remain reserved in reservation_table.
%%
%% @param Pid Navigator process identifier
%% @returns ok
stop(Pid) ->
    gen_server:call(Pid, stop).

%% =====================
%% gen_server callbacks
%% =====================

init(BotId) ->
    State = #{
        bot_id => BotId,
        phase => waiting,
        position => undefined,
        destination => undefined,
        path => [],
        battery => ?DEFAULT_BATTERY,
        current_index => 0
    },
    {ok, State}.

handle_call({set_initial_position, Coord}, _From, State) ->
    case valid_coord(Coord) of
        false ->
            {reply, {error, invalid_coordinate}, State};
        true ->
            case reservation_table:is_reserved(Coord) of
                {ok, false} ->
                    case reservation_table:reserve(maps:get(bot_id, State), [Coord]) of
                        {ok, reserved} ->
                            NewState = State#{position => Coord},
                            {reply, ok, NewState};
                        {error, Reason} ->
                            {reply, {error, Reason}, State}
                    end;
                {ok, {true, _OtherBot}} ->
                    {reply, {error, {position_reserved, Coord}}, State};
                {error, Reason} ->
                    {reply, {error, Reason}, State}
            end
    end;

handle_call(get_current_position, _From, State) ->
    Position = maps:get(position, State),
    case Position of
        undefined ->
            {reply, {error, no_position}, State};
        Pos ->
            {reply, {ok, Pos}, State}
    end;

handle_call({goto, Source, Destination}, _From, State) ->
    case handle_goto(Source, Destination, State) of
        {ok, Reply, NewState} ->
            {reply, Reply, NewState};
        {error, Reply, NewState} ->
            {reply, Reply, NewState}
    end;

handle_call(get_state, _From, State) ->
    {reply, {ok, State}, State};

handle_call(stop, _From, State) ->
    {stop, normal, ok, State};

handle_call(_UnknownRequest, _From, State) ->
    {reply, {error, unknown_request}, State}.

handle_cast(_UnknownCast, State) ->
    {noreply, State}.

handle_info(next_step, State) ->
    handle_next_step(State);

handle_info(_UnknownInfo, State) ->
    {noreply, State}.

terminate(_Reason, _State) ->
    ok.

code_change(_OldVsn, State, _Extra) ->
    {ok, State}.

%% =====================
%% Goto flow
%% =====================

handle_goto(Source, Destination, State) ->
    BotId = maps:get(bot_id, State),
    log_move_start(BotId, Source, Destination),
    case validate_goto(Source, Destination, State) of
        ok ->
            State1 = State#{
                position => Source,
                destination => Destination,
                phase => planning
            },
            plan_and_reserve_window(Source, State1);
        {error, Reason} ->
            log_error(BotId, Reason),
            NewState = State#{phase => error},
            {error, {error, Reason}, NewState}
    end.

validate_goto(Source, Destination, State) ->
    Battery = maps:get(battery, State),
    Phase = maps:get(phase, State),
    Position = maps:get(position, State),

    case valid_coord(Source) andalso valid_coord(Destination) of
        false ->
            {error, invalid_coordinate};

        true when Battery < ?MIN_BATTERY_FOR_MOVE ->
            {error, low_battery};

        true when Phase =:= moving; Phase =:= planning ->
            {error, already_moving};

        true ->
            case Position of
                undefined ->
                    ok;
                Position ->
                    ok;
                _ ->
                    {error, invalid_source}
            end
    end.

%% =====================
%% Planning + reservation
%% =====================

plan_and_reserve_window(CurrentPosition, State) ->
    Destination = maps:get(destination, State),
    BotId = maps:get(bot_id, State),

    case path_planner:plan(CurrentPosition, Destination, #{window_size => ?DEFAULT_WINDOW_SIZE}) of
        {ok, _PathType, Path} ->
            case reservation_table:reserve(BotId, Path) of
                {ok, reserved} ->
                    log_window_reserved(BotId, Path),
                    MovingState = State#{
                        phase => moving,
                        path => Path,
                        current_index => 0
                    },
                    erlang:send_after(0, self(), next_step),
                    {ok, {ok, started, Path}, MovingState};

                {error, Reason} ->
                    log_reservation_conflict(BotId, Reason),
                    ErrorState = State#{phase => error},
                    {error, {error, Reason}, ErrorState}
            end;

        {error, Reason} ->
            log_planning_error(BotId, Reason),
            ErrorState = State#{phase => error},
            {error, {error, Reason}, ErrorState}
    end.

%% Used internally after one window completes.
replan_next_window(State) ->
    CurrentPosition = maps:get(position, State),
    PlanningState = State#{
        phase => planning,
        path => [],
        current_index => 0
    },

    case plan_and_reserve_window(CurrentPosition, PlanningState) of
        {ok, _Reply, NewState} ->
            {noreply, NewState};
        {error, _Reply, NewState} ->
            {noreply, NewState}
    end.

%% =====================
%% Movement simulation
%% =====================

handle_next_step(State) ->
    Path = maps:get(path, State),
    Index = maps:get(current_index, State),
    BotId = maps:get(bot_id, State),

    case Index >= length(Path) of
        true ->
            handle_window_completed(State);

        false ->
            Coord = lists:nth(Index + 1, Path),

            case Index of
                0 ->
                    ok;
                _ ->
                    PrevCoord = lists:nth(Index, Path),
                    reservation_table:release(BotId, [PrevCoord])
            end,

            log_coordinate_transition(BotId, maps:get(position, State), Coord),

            NewState = State#{
                position => Coord,
                current_index => Index + 1
            },

            erlang:send_after(?STEP_DELAY_MS, self(), next_step),

            {noreply, NewState}
    end.

handle_window_completed(State) ->
    Position = maps:get(position, State),
    Destination = maps:get(destination, State),
    BotId = maps:get(bot_id, State),
    Path = maps:get(path, State),

    log_window_completed(BotId, Position),

    %% Release current window’s final coordinate.
    %% If we do not release it, the same bot can still re-reserve it,
    %% but keeping old reservations around pollutes reservation_table.
    reservation_table:release(BotId, Path),

    case Position =:= Destination of
        true ->
            log_destination_reached(BotId, Position),
            CompletedState = State#{
                phase => completed,
                path => [],
                current_index => 0
            },
            {noreply, CompletedState};

        false ->
            log_replanning(BotId, Position, Destination),
            replan_next_window(State#{
                path => [],
                current_index => 0
            })
    end.

%% =====================
%% Logging helpers
%% =====================

log_move_start(BotId, From, To) ->
    io:format("Bot ~p started moving from ~p to ~p~n", [BotId, From, To]).

log_window_reserved(BotId, Path) ->
    io:format("Bot ~p reserved window: ~p~n", [BotId, Path]).

log_coordinate_transition(BotId, From, To) ->
    io:format("Bot ~p moved from ~p to ~p~n", [BotId, From, To]).

log_window_completed(BotId, Position) ->
    io:format("Bot ~p completed window at ~p~n", [BotId, Position]).

log_replanning(BotId, From, To) ->
    io:format("Bot ~p replanning from ~p to ~p~n", [BotId, From, To]).

log_destination_reached(BotId, Position) ->
    io:format("Bot ~p reached final destination ~p~n", [BotId, Position]).

log_reservation_conflict(BotId, Reason) ->
    io:format("Bot ~p reservation conflict: ~p~n", [BotId, Reason]).

log_planning_error(BotId, Reason) ->
    io:format("Bot ~p planning error: ~p~n", [BotId, Reason]).

log_error(BotId, Reason) ->
    io:format("Bot ~p error: ~p~n", [BotId, Reason]).

%% =====================
%% Validation helpers
%% =====================

valid_bot_id(BotId) ->
    is_atom(BotId) andalso BotId =/= undefined.

valid_coord({X, Y}) when is_integer(X), is_integer(Y), X >= 0, Y >= 0 ->
    true;
valid_coord(_) ->
    false.