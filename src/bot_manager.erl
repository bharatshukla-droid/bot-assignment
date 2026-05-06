%% @doc Bot Manager - Registry and dispatcher for navigator processes.
%% 
%% Each bot in the system has one navigator_agent process that handles its movement.
%% This module manages the mapping between bot IDs and navigator PIDs, ensuring
%% reusability of navigator processes across multiple move requests.
%% 
%% The bot_manager is a gen_server that maintains a map of {BotId -> NavigatorPid}.
%% It is registered locally as 'bot_manager' and must be started before use.

-module(bot_manager).

-behaviour(gen_server).

-export([
    start_link/0,
    add_bot/2,
    move/2,
    get_navigator/1,
    stop/0
]).

-export([
    init/1,
    handle_call/3,
    handle_cast/2,
    handle_info/2,
    terminate/2,
    code_change/3
]).

-define(SERVER, ?MODULE).

-type bot_id() :: atom().
-type coord() :: {non_neg_integer(), non_neg_integer()}.
-type path() :: [coord()].

-spec start_link() -> {ok, pid()} | {error, term()}.
-spec add_bot(bot_id(), coord()) -> {ok, added} | {error, term()}.
-spec move(bot_id(), coord()) -> {ok, started, path()} | {error, term()}.
-spec get_navigator(bot_id()) -> {ok, pid()} | {error, not_found}.
-spec stop() -> ok.

%% =====================
%% Public API
%% =====================

%% @doc Start the bot_manager server.
%%
%% Registers the gen_server locally as 'bot_manager' with an empty navigator map.
%%
%% @returns {ok, Pid} on success, {error, Reason} on failure (e.g., already started).
start_link() ->
    gen_server:start_link({local, ?SERVER}, ?MODULE, [], []).

%% @doc Add a bot at a starting position.
%%
%% Creates a navigator_agent for the bot and sets its initial position.
%% The navigator will reserve the starting coordinate.
%% This must be called before moving the bot.
%%
%% @param BotId      Atom identifier for the bot
%% @param StartCoord Starting coordinates {X, Y}
%% @returns {ok, added} if bot is successfully initialized,
%%          {error, Reason} if validation fails or coordinate is reserved.
add_bot(BotId, StartCoord) ->
    gen_server:call(?SERVER, {add_bot, BotId, StartCoord}).

%% @doc Move a bot to a destination.
%%
%% Uses the bot's current position as the source.
%% If the bot hasn't been added yet, returns {error, bot_not_initialized}.
%% The navigator will plan a path, reserve coordinates, and begin movement.
%%
%% @param BotId       Atom identifier for the bot
%% @param Destination Target coordinates {X, Y}
%% @returns {ok, started, Path} if movement begins successfully,
%%          {error, Reason} if bot not initialized or validation fails.
move(BotId, Destination) ->
    gen_server:call(?SERVER, {move, BotId, Destination}).

%% @doc Retrieve the navigator process for a bot.
%%
%% If no navigator exists for BotId, returns error.
%% Does not create a new navigator.
%%
%% @param BotId Bot identifier
%% @returns {ok, Pid} if navigator exists, {error, not_found} otherwise.
get_navigator(BotId) ->
    gen_server:call(?SERVER, {get_navigator, BotId}).

%% @doc Stop the bot_manager server.
%%
%% Does not stop navigator processes; they may continue operating.
%%
%% @returns ok
stop() ->
    gen_server:call(?SERVER, stop).

%% =====================
%% gen_server callbacks
%% =====================

init([]) ->
    {ok, #{}}.

handle_call({add_bot, BotId, StartCoord}, _From, State) ->
    case valid_bot_id(BotId) of
        false ->
            {reply, {error, invalid_bot_id}, State};
        true ->
            case maps:get(BotId, State, undefined) of
                undefined ->
                    % Create new navigator with initial position
                    case navigator_agent:start_link(BotId) of
                        {ok, Pid} ->
                            link(Pid),
                            % Set initial position and reserve it
                            case navigator_agent:set_initial_position(Pid, StartCoord) of
                                ok ->
                                    NewState = maps:put(BotId, Pid, State),
                                    {reply, {ok, added}, NewState};
                                {error, Reason} ->
                                    % Clean up the navigator if position setting fails
                                    navigator_agent:stop(Pid),
                                    {reply, {error, Reason}, State}
                            end;
                        {error, Reason} ->
                            {reply, {error, Reason}, State}
                    end;
                _Pid ->
                    {reply, {error, bot_already_exists}, State}
            end
    end;

handle_call({move, BotId, Destination}, _From, State) ->
    case maps:get(BotId, State, undefined) of
        undefined ->
            {reply, {error, bot_not_initialized}, State};
        Pid ->
            % Get current position from navigator and move
            case navigator_agent:get_current_position(Pid) of
                {ok, CurrentPos} ->
                    Result = navigator_agent:goto(Pid, CurrentPos, Destination),
                    {reply, Result, State};
                {error, Reason} ->
                    {reply, {error, Reason}, State}
            end
    end;

handle_call({get_navigator, BotId}, _From, State) ->
    case maps:get(BotId, State, undefined) of
        undefined ->
            {reply, {error, not_found}, State};
        Pid ->
            {reply, {ok, Pid}, State}
    end;

handle_call(stop, _From, State) ->
    {stop, normal, ok, State};

handle_call(_Unknown, _From, State) ->
    {reply, {error, unknown_request}, State}.

handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info({'EXIT', Pid, _Reason}, State) ->
    %% Clean up dead navigator
    NewState = remove_dead_pid(Pid, State),
    {noreply, NewState};

handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, _State) ->
    ok.

code_change(_OldVsn, State, _Extra) ->
    {ok, State}.

%% =====================
%% Internal logic
%% =====================

get_or_create_navigator(BotId, State) ->
    case maps:get(BotId, State, undefined) of
        undefined ->
            {ok, Pid} = navigator_agent:start_link(BotId),
            link(Pid),
            {Pid, maps:put(BotId, Pid, State)};
        Pid ->
            {Pid, State}
    end.

remove_dead_pid(Pid, State) ->
    maps:filter(
        fun(_BotId, StoredPid) ->
            StoredPid =/= Pid
        end,
        State
    ).

valid_bot_id(BotId) ->
    is_atom(BotId) andalso BotId =/= undefined.