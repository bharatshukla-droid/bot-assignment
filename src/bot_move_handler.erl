%% @doc Cowboy handler for POST /bots/:id/move.
%%
%% Body: {"destination": [X, Y]}

-module(bot_move_handler).

-export([init/2]).

init(Req, State) ->
    case cowboy_req:method(Req) of
        <<"POST">> -> handle_move(Req, State);
        _          -> bot_http_api:reply_json(405,
                          #{error => <<"method_not_allowed">>}, Req, State)
    end.

handle_move(Req0, State) ->
    IdBin = cowboy_req:binding(id, Req0),
    {ok, Body, Req1} = cowboy_req:read_body(Req0),
    case parse_move(Body) of
        {ok, Destination} ->
            BotId = binary_to_atom(IdBin, utf8),
            case bot_manager:move(BotId, Destination) of
                {ok, started, Path} ->
                    bot_http_api:reply_json(200,
                        #{status => <<"started">>,
                          path => [bot_http_api:coord_to_json(C) || C <- Path]},
                        Req1, State);
                {error, bot_not_initialized} ->
                    bot_http_api:reply_json(404,
                        #{error => <<"bot_not_initialized">>}, Req1, State);
                {error, already_moving} ->
                    bot_http_api:reply_json(409,
                        #{error => <<"already_moving">>}, Req1, State);
                {error, {conflict, Coords}} ->
                    bot_http_api:reply_json(409,
                        #{error => <<"conflict">>,
                          conflicts => [bot_http_api:coord_to_json(C) || C <- Coords]},
                        Req1, State);
                {error, Reason} ->
                    bot_http_api:reply_json(400,
                        #{error => to_binary(Reason)}, Req1, State)
            end;
        {error, Reason} ->
            bot_http_api:reply_json(400,
                #{error => to_binary(Reason)}, Req1, State)
    end.

parse_move(Body) ->
    try
        Json = jsx:decode(Body, [return_maps]),
        DestList = maps:get(<<"destination">>, Json),
        bot_http_api:parse_coord(DestList)
    catch
        _:_ -> {error, invalid_json}
    end.

to_binary(B) when is_binary(B) -> B;
to_binary(A) when is_atom(A) -> atom_to_binary(A, utf8);
to_binary(T) -> iolist_to_binary(io_lib:format("~p", [T])).
