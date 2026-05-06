%% @doc Mnesia-backed storage for the reservation table.
%%
%% Owns the `reservation' table and exposes transactional helpers that
%% reservation_table delegates to. All read/write helpers run inside a
%% single mnesia:transaction/1 so reserve/release are atomic.
%%
%% Table is RAM-only (ram_copies) and node-local; this matches the
%% previous in-memory map semantics with no schema/persistence setup.

-module(mnesia_store).

-export([
    setup/0,
    reset/0,
    reserve/2,
    release/2,
    is_reserved/1,
    get_state/0
]).

-record(reservation, {
    coord,
    bot_id
}).

-define(TABLE, reservation).

%% =====================
%% Public API
%% =====================

%% @doc Start Mnesia (if not already started) and ensure the
%% reservation table exists. Idempotent.
setup() ->
    ok = ensure_started(),
    ok = ensure_table(),
    ok.

%% @doc Remove all rows from the reservation table.
%% Used by tests to start each case from a clean slate.
reset() ->
    {atomic, ok} = mnesia:clear_table(?TABLE),
    ok.

%% @doc Atomically reserve a path for BotId.
%% Returns {error, {conflict, Coords}} if any coord is owned by
%% another bot; same-bot re-reservation is allowed.
reserve(BotId, Path) ->
    F = fun() ->
        Conflicts = [C || C <- Path, conflicts_with(C, BotId)],
        case Conflicts of
            [] ->
                lists:foreach(
                    fun(Coord) ->
                        mnesia:write(#reservation{coord = Coord, bot_id = BotId})
                    end,
                    Path
                ),
                {ok, reserved};
            _ ->
                {error, {conflict, Conflicts}}
        end
    end,
    run(F).

%% @doc Atomically release coordinates owned by BotId.
%% If any coord in Path is owned by a different bot, the whole
%% release fails with {error, not_owner} and nothing is removed.
%% Unreserved coords are silently skipped (matches prior behaviour).
release(BotId, Path) ->
    F = fun() ->
        case lists:any(fun(C) -> conflicts_with(C, BotId) end, Path) of
            true ->
                {error, not_owner};
            false ->
                lists:foreach(
                    fun(Coord) ->
                        case mnesia:read({?TABLE, Coord}) of
                            [#reservation{bot_id = BotId}] ->
                                mnesia:delete({?TABLE, Coord});
                            _ ->
                                ok
                        end
                    end,
                    Path
                ),
                {ok, released}
        end
    end,
    run(F).

%% @doc Look up a single coord. {ok, false} | {ok, {true, BotId}}.
is_reserved(Coord) ->
    F = fun() ->
        case mnesia:read({?TABLE, Coord}) of
            [] ->
                {ok, false};
            [#reservation{bot_id = BotId}] ->
                {ok, {true, BotId}}
        end
    end,
    run(F).

%% @doc Return the full reservation set as #{Coord => BotId}.
%% Shape matches what the old in-memory map exposed.
get_state() ->
    F = fun() ->
        mnesia:foldl(
            fun(#reservation{coord = Coord, bot_id = BotId}, Acc) ->
                Acc#{Coord => BotId}
            end,
            #{},
            ?TABLE
        )
    end,
    {ok, run(F)}.

%% =====================
%% Internal
%% =====================

%% A coord conflicts iff it's owned by some bot other than BotId.
conflicts_with(Coord, BotId) ->
    case mnesia:read({?TABLE, Coord}) of
        [] -> false;
        [#reservation{bot_id = BotId}] -> false;
        [#reservation{}] -> true
    end.

run(F) ->
    {atomic, Result} = mnesia:transaction(F),
    Result.

ensure_started() ->
    case mnesia:start() of
        ok -> ok;
        {error, {already_started, mnesia}} -> ok
    end.

ensure_table() ->
    case lists:member(?TABLE, mnesia:system_info(tables)) of
        true ->
            ok = mnesia:wait_for_tables([?TABLE], 5000);
        false ->
            {atomic, ok} = mnesia:create_table(?TABLE, [
                {attributes, record_info(fields, reservation)},
                {type, set},
                {ram_copies, [node()]}
            ]),
            ok
    end.
