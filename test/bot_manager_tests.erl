-module(bot_manager_tests).

-include_lib("eunit/include/eunit.hrl").

setup() ->
    case whereis(reservation_table) of
        undefined -> ok;
        _ -> reservation_table:stop()
    end,
    {ok, _} = reservation_table:start_link(),
    ok = mnesia_store:reset(),

    case whereis(bot_manager) of
        undefined -> ok;
        _ -> bot_manager:stop()
    end,
    {ok, _} = bot_manager:start_link(),
    ok.

cleanup(_) ->
    catch bot_manager:stop(),
    catch reservation_table:stop().

basic_move_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            {ok, added} = bot_manager:add_bot(bot_1, {0,0}),
            Result = bot_manager:move(bot_1, {2,2}),

            [
                ?_assertMatch({ok, started, _}, Result)
            ]
        end
    }.

navigator_reuse_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            {ok, added} = bot_manager:add_bot(bot_1, {0,0}),
            _ = bot_manager:move(bot_1, {1,1}),
            {ok, Pid1} = bot_manager:get_navigator(bot_1),

            timer:sleep(500),

            _ = bot_manager:move(bot_1, {2,2}),
            {ok, Pid2} = bot_manager:get_navigator(bot_1),

            [
                ?_assertEqual(Pid1, Pid2)
            ]
        end
    }.