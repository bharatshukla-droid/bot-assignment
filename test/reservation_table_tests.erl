-module(reservation_table_tests).

-include_lib("eunit/include/eunit.hrl").

%% =====================
%% Test setup helpers
%% =====================

setup() ->
    case whereis(reservation_table) of
        undefined ->
            ok;
        _ ->
            reservation_table:stop()
    end,
    {ok, Pid} = reservation_table:start_link(),
    ok = mnesia_store:reset(),
    Pid.

cleanup(_) ->
    case whereis(reservation_table) of
        undefined ->
            ok;
        _Pid ->
            reservation_table:stop()
    end.

%% =====================
%% Tests
%% =====================

reserve_success_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            Result = reservation_table:reserve(bot_1, [{0, 0}, {0, 1}]),
            {ok, State} = reservation_table:get_state(),

            [
                ?_assertEqual({ok, reserved}, Result),
                ?_assertEqual(bot_1, maps:get({0, 0}, State)),
                ?_assertEqual(bot_1, maps:get({0, 1}, State))
            ]
        end
    }.

reserve_conflict_is_atomic_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            {ok, reserved} = reservation_table:reserve(bot_1, [{0, 0}]),

            Result = reservation_table:reserve(bot_2, [{0, 0}, {0, 1}]),
            {ok, State} = reservation_table:get_state(),

            [
                ?_assertEqual({error, {conflict, [{0, 0}]}}, Result),
                ?_assertEqual(bot_1, maps:get({0, 0}, State)),
                ?_assertEqual(false, maps:is_key({0, 1}, State))
            ]
        end
    }.

same_bot_can_rereserve_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            {ok, reserved} = reservation_table:reserve(bot_1, [{0, 0}]),
            Result = reservation_table:reserve(bot_1, [{0, 0}, {0, 1}]),
            {ok, State} = reservation_table:get_state(),

            [
                ?_assertEqual({ok, reserved}, Result),
                ?_assertEqual(bot_1, maps:get({0, 0}, State)),
                ?_assertEqual(bot_1, maps:get({0, 1}, State))
            ]
        end
    }.

release_success_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            {ok, reserved} = reservation_table:reserve(bot_1, [{0, 0}]),
            Result = reservation_table:release(bot_1, [{0, 0}]),
            {ok, State} = reservation_table:get_state(),

            [
                ?_assertEqual({ok, released}, Result),
                ?_assertEqual(false, maps:is_key({0, 0}, State))
            ]
        end
    }.

release_cannot_remove_another_bots_reservation_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            {ok, reserved} = reservation_table:reserve(bot_1, [{0, 0}]),

            Result = reservation_table:release(bot_2, [{0, 0}]),
            {ok, State} = reservation_table:get_state(),

            [
                ?_assertEqual({error, not_owner}, Result),
                ?_assertEqual(bot_1, maps:get({0, 0}, State))
            ]
        end
    }.

empty_path_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            [
                ?_assertEqual({error, empty_path}, reservation_table:reserve(bot_1, [])),
                ?_assertEqual({error, empty_path}, reservation_table:release(bot_1, []))
            ]
        end
    }.

invalid_coordinate_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            [
                ?_assertEqual({error, invalid_coordinate}, reservation_table:reserve(bot_1, [{-1, 0}])),
                ?_assertEqual({error, invalid_coordinate}, reservation_table:reserve(bot_1, [{1, x}])),
                ?_assertEqual({error, invalid_coordinate}, reservation_table:is_reserved({-1, 0}))
            ]
        end
    }.

invalid_bot_id_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            [
                ?_assertEqual({error, invalid_bot_id}, reservation_table:reserve(undefined, [{0, 0}])),
                ?_assertEqual({error, invalid_bot_id}, reservation_table:reserve(123, [{0, 0}])),
                ?_assertEqual({error, invalid_bot_id}, reservation_table:release("bot_1", [{0, 0}]))
            ]
        end
    }.

is_reserved_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            {ok, reserved} = reservation_table:reserve(bot_1, [{0, 0}]),

            [
                ?_assertEqual({ok, {true, bot_1}}, reservation_table:is_reserved({0, 0})),
                ?_assertEqual({ok, false}, reservation_table:is_reserved({1, 1}))
            ]
        end
    }.

unknown_request_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            Result = gen_server:call(reservation_table, unexpected_request),
            [
                ?_assertEqual({error, unknown_request}, Result)
            ]
        end
    }.