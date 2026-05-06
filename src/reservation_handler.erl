%% @doc Cowboy handler for GET /reservations.
%%
%% Returns the full reservation table as a JSON array of pairs:
%%   {"reservations": [{"coord": [X, Y], "bot_id": "bot_1"}, ...]}
%%
%% (We can't use coords as JSON object keys because keys must be
%% strings, so we model each reservation as an object instead.)

-module(reservation_handler).

-export([init/2]).

init(Req, State) ->
    case cowboy_req:method(Req) of
        <<"GET">> ->
            {ok, Map} = reservation_table:get_state(),
            Body = #{reservations => [
                #{coord => bot_http_api:coord_to_json(Coord),
                  bot_id => atom_to_binary(BotId, utf8)}
                || {Coord, BotId} <- maps:to_list(Map)
            ]},
            bot_http_api:reply_json(200, Body, Req, State);
        _ ->
            bot_http_api:reply_json(405,
                #{error => <<"method_not_allowed">>}, Req, State)
    end.
