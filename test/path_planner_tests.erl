-module(path_planner_tests).

-include_lib("eunit/include/eunit.hrl").

same_source_destination_test() ->
    ?assertEqual(
        {ok, goal, [{0, 0}]},
        path_planner:plan({0, 0}, {0, 0}, #{window_size => 3})
    ).

x_then_y_path_test() ->
    ?assertEqual(
        {ok, goal, [{0, 0}, {1, 0}, {2, 0}, {2, 1}, {2, 2}]},
        path_planner:plan({0, 0}, {2, 2}, #{window_size => 10})
    ).

reverse_x_path_test() ->
    ?assertEqual(
        {ok, goal, [{2, 0}, {1, 0}, {0, 0}]},
        path_planner:plan({2, 0}, {0, 0}, #{window_size => 10})
    ).

reverse_y_path_test() ->
    ?assertEqual(
        {ok, goal, [{0, 2}, {0, 1}, {0, 0}]},
        path_planner:plan({0, 2}, {0, 0}, #{window_size => 10})
    ).

windowed_path_test() ->
    ?assertEqual(
        {ok, window, [{0, 0}, {1, 0}, {2, 0}]},
        path_planner:plan({0, 0}, {2, 2}, #{window_size => 3})
    ).

default_window_returns_goal_test() ->
    ?assertEqual(
        {ok, goal, [{0, 0}, {1, 0}, {1, 1}]},
        path_planner:plan({0, 0}, {1, 1}, #{})
    ).

invalid_source_test() ->
    ?assertEqual(
        {error, invalid_coordinate},
        path_planner:plan({-1, 0}, {1, 1}, #{window_size => 3})
    ).

invalid_destination_test() ->
    ?assertEqual(
        {error, invalid_coordinate},
        path_planner:plan({0, 0}, {x, 1}, #{window_size => 3})
    ).

invalid_window_size_test() ->
    ?assertEqual(
        {error, invalid_window_size},
        path_planner:plan({0, 0}, {1, 1}, #{window_size => 0})
    ).