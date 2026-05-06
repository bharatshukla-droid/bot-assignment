-module(nav_orchestrator_tests).

-include_lib("eunit/include/eunit.hrl").

setup() ->
    %% Tear down the whole supervision tree if it's up. Stopping
    %% individual children would trip nav_sup's one_for_all restart
    %% cap across consecutive tests.
    stop_sup(),
    {ok, started} = nav_orchestrator:start(),
    ok = mnesia_store:reset(),
    ok.

cleanup(_) ->
    stop_sup().

stop_sup() ->
    case whereis(nav_sup) of
        undefined ->
            ok;
        SupPid ->
            unlink(SupPid),
            MRef = erlang:monitor(process, SupPid),
            exit(SupPid, shutdown),
            receive {'DOWN', MRef, process, SupPid, _} -> ok
            after 1000 -> ok
            end
    end.

%% =====================
%% Happy Flow Tests
%% =====================

orchestrator_start_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            [
                ?_assertEqual({ok, started}, nav_orchestrator:start())
            ]
        end
    }.

add_bot_happy_flow_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            Result = nav_orchestrator:add_bot(bot_1, {0, 0}),
            [
                ?_assertEqual({ok, added}, Result)
            ]
        end
    }.

move_bot_happy_flow_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            {ok, added} = nav_orchestrator:add_bot(bot_1, {0, 0}),
            Result = nav_orchestrator:move_bot(bot_1, {2, 2}),
            {ok, State} = nav_orchestrator:get_bot_state(bot_1),
            Phase = maps:get(phase, State),

            [
                ?_assertMatch({ok, started, _Path}, Result),
                ?_assertEqual(moving, Phase)
            ]
        end
    }.

get_bot_state_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            {ok, added} = nav_orchestrator:add_bot(bot_1, {0, 0}),
            {ok, State} = nav_orchestrator:get_bot_state(bot_1),

            [
                ?_assertEqual(bot_1, maps:get(bot_id, State)),
                ?_assertEqual({0, 0}, maps:get(position, State)),
                ?_assertEqual(waiting, maps:get(phase, State))
            ]
        end
    }.

get_reservations_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            {ok, added} = nav_orchestrator:add_bot(bot_1, {0, 0}),
            {ok, added} = nav_orchestrator:add_bot(bot_2, {5, 5}),
            {ok, Reservations} = nav_orchestrator:get_reservations(),

            [
                ?_assertEqual(bot_1, maps:get({0, 0}, Reservations)),
                ?_assertEqual(bot_2, maps:get({5, 5}, Reservations))
            ]
        end
    }.

%% =====================
%% Error Cases
%% =====================

invalid_coordinate_on_add_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            [
                ?_assertEqual({error, invalid_coordinate}, nav_orchestrator:add_bot(bot_1, {-1, 0})),
                ?_assertEqual({error, invalid_coordinate}, nav_orchestrator:add_bot(bot_1, {0, x})),
                ?_assertEqual({error, invalid_coordinate}, nav_orchestrator:add_bot(bot_1, not_a_coord))
            ]
        end
    }.

move_nonexistent_bot_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            Result = nav_orchestrator:move_bot(nonexistent_bot, {2, 2}),
            [
                ?_assertEqual({error, bot_not_found}, Result)
            ]
        end
    }.

get_state_nonexistent_bot_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            Result = nav_orchestrator:get_bot_state(nonexistent_bot),
            [
                ?_assertEqual({error, not_found}, Result)
            ]
        end
    }.

position_already_reserved_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            {ok, added} = nav_orchestrator:add_bot(bot_1, {0, 0}),
            Result = nav_orchestrator:add_bot(bot_2, {0, 0}),

            [
                ?_assertEqual({error, {position_reserved, {0, 0}}}, Result)
            ]
        end
    }.

%% =====================
%% Multi-bot Scenarios
%% =====================

multiple_bots_independent_movement_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            {ok, added} = nav_orchestrator:add_bot(bot_1, {0, 0}),
            {ok, added} = nav_orchestrator:add_bot(bot_2, {5, 5}),

            {ok, started, _Path1} = nav_orchestrator:move_bot(bot_1, {2, 2}),
            {ok, started, _Path2} = nav_orchestrator:move_bot(bot_2, {7, 7}),

            {ok, State1} = nav_orchestrator:get_bot_state(bot_1),
            {ok, State2} = nav_orchestrator:get_bot_state(bot_2),

            [
                ?_assertEqual(moving, maps:get(phase, State1)),
                ?_assertEqual(moving, maps:get(phase, State2)),
                ?_assertEqual({2, 2}, maps:get(destination, State1)),
                ?_assertEqual({7, 7}, maps:get(destination, State2))
            ]
        end
    }.

%% =====================
%% State Consistency
%% =====================

bot_position_in_state_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            {ok, added} = nav_orchestrator:add_bot(bot_1, {3, 4}),
            {ok, State} = nav_orchestrator:get_bot_state(bot_1),
            Position = maps:get(position, State),

            [
                ?_assertEqual({3, 4}, Position)
            ]
        end
    }.

orchestrator_initialization_idempotent_test_() ->
    {
        setup,
        fun setup/0,
        fun cleanup/1,
        fun(_) ->
            Result1 = nav_orchestrator:start(),
            Result2 = nav_orchestrator:start(),

            [
                ?_assertEqual({ok, started}, Result1),
                ?_assertEqual({ok, started}, Result2)
            ]
        end
    }.
