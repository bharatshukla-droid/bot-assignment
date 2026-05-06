-module(deadlock_simulation_tests).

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

two_bots_blocking_each_other_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            %% Simulate bot_1 occupying {0,0}
            {ok, reserved} = reservation_table:reserve(bot_1, [{0,0}]),

            %% Simulate bot_2 occupying {1,0}
            {ok, reserved} = reservation_table:reserve(bot_2, [{1,0}]),

            %% bot_1 wants to move into bot_2's coordinate
            Bot1Move = bot_manager:move(bot_1, {0,0}, {1,0}),

            %% bot_2 wants to move into bot_1's coordinate
            Bot2Move = bot_manager:move(bot_2, {1,0}, {0,0}),

            [
                ?_assertEqual({error, {conflict, [{1,0}]}}, Bot1Move),
                ?_assertEqual({error, {conflict, [{0,0}]}}, Bot2Move)
            ]
        end
    }.

reservation_state_remains_stable_after_deadlock_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            {ok, reserved} = reservation_table:reserve(bot_1, [{0,0}]),
            {ok, reserved} = reservation_table:reserve(bot_2, [{1,0}]),

            _ = bot_manager:move(bot_1, {0,0}, {1,0}),
            _ = bot_manager:move(bot_2, {1,0}, {0,0}),

            {ok, State} = reservation_table:get_state(),

            [
                ?_assertEqual(bot_1, maps:get({0,0}, State)),
                ?_assertEqual(bot_2, maps:get({1,0}, State))
            ]
        end
    }.