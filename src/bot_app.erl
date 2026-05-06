-module(bot_app).
-behaviour(application).

-export([start/2, stop/1]).

start(_StartType, _StartArgs) ->
    case nav_sup:start_link() of
        {ok, SupPid} ->
            ok = bot_http_api:start(),
            {ok, SupPid};
        {error, {already_started, SupPid}} ->
            ok = bot_http_api:start(),
            {ok, SupPid};
        {error, Reason} ->
            {error, Reason}
    end.

stop(_State) ->
    catch bot_http_api:stop(),
    ok.
