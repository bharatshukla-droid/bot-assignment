%% @doc HTTP API entry point.
%%
%% Owns the Cowboy listener lifecycle and the URL→handler dispatch.
%% Started from bot_app:start/2 once nav_sup is up; stopped from
%% bot_app:stop/1.
%%
%% Routes:
%%   POST /bots                 add a bot at a starting coord
%%   GET  /bots/:id             read bot state
%%   POST /bots/:id/move        move a bot to a destination
%%   GET  /reservations         dump the reservation table
%%
%% Also provides JSON helpers shared by every handler so each handler
%% module stays focused on its route.

-module(bot_http_api).

-export([
    start/0,
    stop/0,
    port/0,
    %% shared helpers used by handler modules
    reply_json/4,
    parse_coord/1,
    coord_to_json/1
]).

-define(LISTENER, http_api).

start() ->
    Dispatch = cowboy_router:compile([
        {'_', [
            {"/bots",            bot_handler,         []},
            {"/bots/:id",        bot_handler,         []},
            {"/bots/:id/move",   bot_move_handler,    []},
            {"/reservations",    reservation_handler, []}
        ]}
    ]),
    {ok, _} = cowboy:start_clear(?LISTENER,
        [{port, port()}],
        #{env => #{dispatch => Dispatch}}
    ),
    ok.

stop() ->
    cowboy:stop_listener(?LISTENER).

port() ->
    application:get_env(bot_app, http_port, 8080).

%% Send a JSON response and finish the handler callback.
reply_json(Status, Body, Req, State) ->
    Json = jsx:encode(Body),
    Reply = cowboy_req:reply(
        Status,
        #{<<"content-type">> => <<"application/json">>},
        Json,
        Req
    ),
    {ok, Reply, State}.

%% JSON gives us [X, Y]; the rest of the system uses {X, Y}.
parse_coord([X, Y]) when is_integer(X), is_integer(Y), X >= 0, Y >= 0 ->
    {ok, {X, Y}};
parse_coord(_) ->
    {error, invalid_coordinate}.

%% Reverse direction for outbound payloads.
coord_to_json({X, Y}) -> [X, Y];
coord_to_json(undefined) -> null.
