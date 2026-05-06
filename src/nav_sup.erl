%% @doc Navigation Supervisor - OTP supervisor for bot management infrastructure.
%%
%% Manages the lifecycle of core processes using OTP supervision principles:
%% - reservation_table: stores and coordinates resource reservations
%% - bot_manager: registry and router for navigator processes
%%
%% Restart Strategy: one_for_all
%% If either critical service fails, all are restarted.
%% This ensures consistent state across the system.

-module(nav_sup).

-behaviour(supervisor).

-export([
    start_link/0
]).

-export([
    init/1
]).

-define(SERVER, ?MODULE).

%% =====================
%% Public API
%% =====================

%% @doc Start the navigation supervisor.
%%
%% Launches the supervisor which manages reservation_table and bot_manager.
%% Should only be called once per application lifetime.
%%
%% @returns {ok, Pid} on success, {error, Reason} on failure.
start_link() ->
    supervisor:start_link({local, ?SERVER}, ?MODULE, []).

%% =====================
%% Supervisor Callbacks
%% =====================

%% @doc Initialize supervisor with child specifications.
%%
%% Defines two critical children:
%% - reservation_table: stateful server for coordinate reservations
%% - bot_manager: stateful registry for bot navigators
%%
%% Restart strategy: one_for_all
%% If any child crashes, all are restarted to maintain consistency.
%%
%% @returns {ok, {SupFlags, ChildSpecs}} supervisor configuration
init([]) ->
    SupFlags = #{
        strategy => one_for_all,
        intensity => 3,
        period => 60
    },

    ReservationTableSpec = #{
        id => reservation_table,
        start => {reservation_table, start_link, []},
        restart => permanent,
        shutdown => 5000,
        type => worker,
        modules => [reservation_table]
    },

    BotManagerSpec = #{
        id => bot_manager,
        start => {bot_manager, start_link, []},
        restart => permanent,
        shutdown => 5000,
        type => worker,
        modules => [bot_manager]
    },

    ChildSpecs = [ReservationTableSpec, BotManagerSpec],

    {ok, {SupFlags, ChildSpecs}}.
