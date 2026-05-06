%% @doc Reservation Table - Central coordinator for conflict-free pathfinding.
%%
%% Provides atomic reserve/release operations to prevent collisions.
%% State is persisted in a Mnesia RAM table (see mnesia_store); this
%% gen_server keeps the public API stable and centralises validation.
%%
%% Reserve operations are atomic: if any coordinate in a path conflicts,
%% the entire reservation fails and no coordinates are claimed.
%%
%% Release operations allow a bot to relinquish its reservations.
%% A bot can only release coordinates it owns.

-module(reservation_table).

-behaviour(gen_server).

%% Public API
-export([
    start_link/0,
    stop/0,
    reserve/2,
    release/2,
    is_reserved/1,
    get_state/0
]).

%% gen_server callbacks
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
-type reservation_state() :: #{coord() => bot_id()}.

-spec start_link() -> {ok, pid()} | {error, term()}.
-spec stop() -> ok.
-spec reserve(bot_id(), path()) -> {ok, reserved} | {error, term()}.
-spec release(bot_id(), path()) -> {ok, released} | {error, term()}.
-spec is_reserved(coord()) -> {ok, false} | {ok, {true, bot_id()}} | {error, invalid_coordinate}.
-spec get_state() -> {ok, reservation_state()}.

%% =====================
%% Public API
%% =====================

start_link() ->
    gen_server:start_link({local, ?SERVER}, ?MODULE, [], []).

stop() ->
    gen_server:call(?SERVER, stop).

reserve(BotId, Path) ->
    gen_server:call(?SERVER, {reserve, BotId, Path}).

release(BotId, Path) ->
    gen_server:call(?SERVER, {release, BotId, Path}).

is_reserved(Coord) ->
    gen_server:call(?SERVER, {is_reserved, Coord}).

get_state() ->
    gen_server:call(?SERVER, get_state).

%% =====================
%% gen_server callbacks
%% =====================

%% Mnesia is the source of truth; the gen_server itself is stateless
%% and only serves to centralise validation and preserve the existing
%% start_link/stop lifecycle expected by callers.
%%
%% NOTE: we deliberately do NOT clear the table here. State must
%% survive a gen_server crash + supervisor restart — that's the
%% whole point of moving to Mnesia. Tests that need a clean slate
%% should call mnesia_store:reset/0 from their setup.
init([]) ->
    ok = mnesia_store:setup(),
    {ok, []}.

handle_call({reserve, BotId, Path}, _From, State) ->
    case validate_request(BotId, Path) of
        ok ->
            {reply, mnesia_store:reserve(BotId, Path), State};
        {error, Reason} ->
            {reply, {error, Reason}, State}
    end;

handle_call({release, BotId, Path}, _From, State) ->
    case validate_request(BotId, Path) of
        ok ->
            {reply, mnesia_store:release(BotId, Path), State};
        {error, Reason} ->
            {reply, {error, Reason}, State}
    end;

handle_call({is_reserved, Coord}, _From, State) ->
    case valid_coord(Coord) of
        true ->
            {reply, mnesia_store:is_reserved(Coord), State};
        false ->
            {reply, {error, invalid_coordinate}, State}
    end;

handle_call(get_state, _From, State) ->
    {reply, mnesia_store:get_state(), State};

handle_call(stop, _From, State) ->
    {stop, normal, ok, State};

handle_call(_UnknownRequest, _From, State) ->
    {reply, {error, unknown_request}, State}.

handle_cast(_UnknownCast, State) ->
    {noreply, State}.

handle_info(_UnknownInfo, State) ->
    {noreply, State}.

terminate(_Reason, _State) ->
    ok.

code_change(_OldVsn, State, _Extra) ->
    {ok, State}.

%% =====================
%% Validation
%% =====================

validate_request(BotId, Path) ->
    case valid_bot_id(BotId) of
        false ->
            {error, invalid_bot_id};
        true ->
            validate_path(Path)
    end.

valid_bot_id(BotId) ->
    is_atom(BotId) andalso BotId =/= undefined.

validate_path([]) ->
    {error, empty_path};
validate_path(Path) when is_list(Path) ->
    case lists:all(fun valid_coord/1, Path) of
        true -> ok;
        false -> {error, invalid_coordinate}
    end;
validate_path(_Path) ->
    {error, invalid_path}.

valid_coord({X, Y}) when is_integer(X), is_integer(Y), X >= 0, Y >= 0 ->
    true;
valid_coord(_Coord) ->
    false.
