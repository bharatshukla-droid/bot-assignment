%% @doc Cowboy handler for /bots and /bots/:id.
%%
%%   POST /bots         body: {"id": "bot_1", "start": [0, 0]}
%%   GET  /bots/:id     reads a bot's current state
%%
%% Translation only — all business logic lives in bot_manager /
%% navigator_agent. This module's job is parse JSON in, call the
%% Erlang API, format JSON out.

-module(bot_handler).

-export([init/2]).

init(Req, State) ->
    Method = cowboy_req:method(Req),
    IdBinding = cowboy_req:binding(id, Req),
    handle(Method, IdBinding, Req, State).

%% POST /bots — create a new bot.
handle(<<"POST">>, undefined, Req0, State) ->
    {ok, Body, Req1} = cowboy_req:read_body(Req0),
    case parse_add_request(Body) of
        {ok, BotId, StartCoord} ->
            case bot_manager:add_bot(BotId, StartCoord) of
                {ok, added} ->
                    bot_http_api:reply_json(201,
                        #{status => <<"added">>,
                          bot_id => atom_to_binary(BotId, utf8)},
                        Req1, State);
                {error, bot_already_exists} ->
                    bot_http_api:reply_json(409,
                        #{error => <<"bot_already_exists">>}, Req1, State);
                {error, Reason} ->
                    bot_http_api:reply_json(400,
                        #{error => to_binary(Reason)}, Req1, State)
            end;
        {error, Reason} ->
            bot_http_api:reply_json(400,
                #{error => to_binary(Reason)}, Req1, State)
    end;

%% GET /bots/:id — fetch state.
handle(<<"GET">>, IdBin, Req, State) when is_binary(IdBin) ->
    BotId = binary_to_atom(IdBin, utf8),
    case bot_manager:get_navigator(BotId) of
        {ok, Pid} ->
            {ok, BotState} = navigator_agent:get_state(Pid),
            bot_http_api:reply_json(200, normalize_state(BotState), Req, State);
        {error, not_found} ->
            bot_http_api:reply_json(404, #{error => <<"not_found">>}, Req, State)
    end;

handle(_, _, Req, State) ->
    bot_http_api:reply_json(405,
        #{error => <<"method_not_allowed">>}, Req, State).

%% =====================
%% Internal
%% =====================

parse_add_request(Body) ->
    try
        Json = jsx:decode(Body, [return_maps]),
        IdBin = maps:get(<<"id">>, Json),
        true = is_binary(IdBin) andalso byte_size(IdBin) > 0,
        StartList = maps:get(<<"start">>, Json),
        case bot_http_api:parse_coord(StartList) of
            {ok, Coord} -> {ok, binary_to_atom(IdBin, utf8), Coord};
            {error, Reason} -> {error, Reason}
        end
    catch
        _:_ -> {error, invalid_json}
    end.

%% Convert internal state map (atoms / tuples) to JSON-friendly shapes.
normalize_state(State) ->
    #{
        bot_id        => atom_to_binary(maps:get(bot_id, State), utf8),
        phase         => atom_to_binary(maps:get(phase, State), utf8),
        position      => bot_http_api:coord_to_json(maps:get(position, State, undefined)),
        destination   => bot_http_api:coord_to_json(maps:get(destination, State, undefined)),
        path          => [bot_http_api:coord_to_json(C) || C <- maps:get(path, State, [])],
        battery       => maps:get(battery, State, null),
        current_index => maps:get(current_index, State, null)
    }.

to_binary(B) when is_binary(B) -> B;
to_binary(A) when is_atom(A) -> atom_to_binary(A, utf8);
to_binary(T) -> iolist_to_binary(io_lib:format("~p", [T])).
