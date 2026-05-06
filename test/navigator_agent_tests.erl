-module(navigator_agent_tests).

-include_lib("eunit/include/eunit.hrl").

setup() ->
    case whereis(reservation_table) of
        undefined ->
            ok;
        _ ->
            reservation_table:stop()
    end,
    {ok, _ReservationPid} = reservation_table:start_link(),
    ok = mnesia_store:reset(),
    {ok, NavigatorPid} = navigator_agent:start_link(bot_1),
    NavigatorPid.

cleanup(NavigatorPid) ->
    catch navigator_agent:stop(NavigatorPid),
    case whereis(reservation_table) of
        undefined ->
            ok;
        _ ->
            reservation_table:stop()
    end.

successful_goto_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(NavigatorPid) ->
            ok = navigator_agent:set_initial_position(NavigatorPid, {0, 0}),
            Result = navigator_agent:goto(NavigatorPid, {0, 0}, {2, 2}),
            {ok, State} = navigator_agent:get_state(NavigatorPid),

            [
                ?_assertEqual({ok, started, [{0, 0}, {1, 0}, {2, 0}]}, Result),
                ?_assertEqual(moving, maps:get(phase, State)),
                ?_assertEqual({0, 0}, maps:get(position, State)),
                ?_assertEqual({2, 2}, maps:get(destination, State)),
                ?_assertEqual([{0, 0}, {1, 0}, {2, 0}], maps:get(path, State))
            ]
        end
    }.

reservation_conflict_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(NavigatorPid) ->
            ok = navigator_agent:set_initial_position(NavigatorPid, {0, 0}),
            {ok, reserved} = reservation_table:reserve(bot_2, [{1, 0}]),

            Result = navigator_agent:goto(NavigatorPid, {0, 0}, {2, 2}),
            {ok, State} = navigator_agent:get_state(NavigatorPid),

            [
                ?_assertEqual({error, {conflict, [{1, 0}]}}, Result),
                ?_assertEqual(error, maps:get(phase, State))
            ]
        end
    }.

invalid_coordinate_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(NavigatorPid) ->
            ok = navigator_agent:set_initial_position(NavigatorPid, {0, 0}),
            Result = navigator_agent:goto(NavigatorPid, {-1, 0}, {2, 2}),
            {ok, State} = navigator_agent:get_state(NavigatorPid),

            [
                ?_assertEqual({error, invalid_coordinate}, Result),
                ?_assertEqual(error, maps:get(phase, State))
            ]
        end
    }.

already_moving_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(NavigatorPid) ->
            ok = navigator_agent:set_initial_position(NavigatorPid, {0, 0}),
            {ok, started, _Path} = navigator_agent:goto(NavigatorPid, {0, 0}, {2, 2}),
            Result = navigator_agent:goto(NavigatorPid, {2, 2}, {3, 3}),

            [
                ?_assertEqual({error, already_moving}, Result)
            ]
        end
    }.

invalid_bot_id_start_test() ->
    ?assertEqual({error, invalid_bot_id}, navigator_agent:start_link(undefined)).