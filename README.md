# Mini Bot Manager

Multi-agent pathfinding simulation in Erlang. Bots move on a 2D grid; conflicts
are prevented by atomic coordinate reservations stored in Mnesia. An HTTP API
(Cowboy) and a programmatic facade (`nav_orchestrator`) both sit on top of the
same OTP supervision tree.

## Components

- **bot_app** — OTP application. Starts the supervisor and the HTTP listener.
- **nav_sup** — `one_for_all` supervisor over `reservation_table` and `bot_manager`.
- **bot_manager** — gen_server registry mapping `BotId -> navigator pid`.
- **navigator_agent** — gen_server, one per bot. Plans windowed paths, reserves
  coords, simulates step-by-step movement via `erlang:send_after/3`.
- **path_planner** — pure module. Returns a windowed path from source to dest.
- **reservation_table** — gen_server facade. Validates input, delegates to
  `mnesia_store`. Public API unchanged from the original in-memory version.
- **mnesia_store** — owns the Mnesia `reservation` table (`ram_copies`,
  node-local). Provides transactional `reserve/2`, `release/2`, `is_reserved/1`,
  `get_state/0`. Defines `-record(reservation, {coord, bot_id})`.
- **nav_orchestrator** — high-level Erlang facade
  (`add_bot/2`, `move_bot/2`, `get_bot_state/1`, `get_reservations/0`).
- **bot_http_api / bot_handler / bot_move_handler / reservation_handler** —
  Cowboy router and handlers. Translate JSON to Erlang API calls; no business
  logic lives here.

State persists across `reservation_table` crashes (Mnesia survives the
gen_server). Cowboy listener is supervised by Ranch, started/stopped from
`bot_app`.

## Prerequisites

- Erlang/OTP 24 or later (developed on OTP 26)
- rebar3
- Default HTTP port is **8765** (override with `application:set_env(bot_app, http_port, N)` or edit `src/bot_app.app.src`)

## Build

```
rebar3 compile
```

This fetches deps (`cowboy`, `cowlib`, `ranch`, `jsx`) into `_build/` and
compiles the project. There is no hand-built `ebin/` — rebar3 owns its output.

## Run

Start the full app (HTTP listener included) with the rebar3 shell:

```
rebar3 shell
```

`rebar3 shell` auto-starts `bot_app`. To start manually inside an Erlang shell
(`erl -pa _build/default/lib/*/ebin`):

```erlang
application:ensure_all_started(bot_app).
```

Stop:

```erlang
application:stop(bot_app).
```

## Test

```
rebar3 eunit
```

Run a single suite:

```
rebar3 eunit --module=reservation_table_tests
```

Test sources live in `test/`. Each test setup explicitly calls
`mnesia_store:reset/0` for a clean slate; the production module no longer
clears Mnesia on `init/1`.

## HTTP API

| Method | Path                | Body                                | Response |
|--------|---------------------|-------------------------------------|----------|
| POST   | `/bots`             | `{"id": "bot_1", "start": [0, 0]}`  | `201 {status, bot_id}` / `409 bot_already_exists` / `400` |
| GET    | `/bots/:id`         | —                                   | `200 <state>` / `404 not_found` |
| POST   | `/bots/:id/move`    | `{"destination": [2, 2]}`           | `200 {status, path}` / `409 conflict` or `already_moving` / `404` / `400` |
| GET    | `/reservations`     | —                                   | `200 {reservations: [{coord, bot_id}, ...]}` |

Coords on the wire are JSON arrays `[X, Y]`; internally they are tuples
`{X, Y}`. Bot IDs are strings on the wire and atoms internally.

### Quick smoke test

```
curl -X POST http://localhost:8765/bots \
     -H "Content-Type: application/json" \
     -d '{"id":"bot_1","start":[0,0]}'

curl -X POST http://localhost:8765/bots/bot_1/move \
     -H "Content-Type: application/json" \
     -d '{"destination":[2,2]}'

curl http://localhost:8765/bots/bot_1
curl http://localhost:8765/reservations
```

The HTTP response returns as soon as the path window is reserved, not when the
bot finishes moving. Movement continues asynchronously; poll
`GET /bots/:id` to see progress.

## Programmatic API

In `rebar3 shell`:

```erlang
%% High-level facade
nav_orchestrator:add_bot(bot_1, {0, 0}).
nav_orchestrator:move_bot(bot_1, {2, 2}).
nav_orchestrator:get_bot_state(bot_1).
nav_orchestrator:get_reservations().

%% Or directly
bot_manager:add_bot(bot_1, {0, 0}).
bot_manager:move(bot_1, {2, 2}).
{ok, Pid} = bot_manager:get_navigator(bot_1).
navigator_agent:get_state(Pid).
```

Inspect Mnesia directly:

```erlang
mnesia:table_info(reservation, size).
mnesia:transaction(fun() ->
    mnesia:select(reservation, [{'_', [], ['$_']}])
end).
```

## Module API reference

### bot_manager
- `start_link() -> {ok, Pid}`
- `add_bot(BotId, StartCoord) -> {ok, added} | {error, Reason}`
- `move(BotId, Destination) -> {ok, started, Path} | {error, Reason}`
- `get_navigator(BotId) -> {ok, Pid} | {error, not_found}`
- `stop() -> ok`

### navigator_agent
- `start_link(BotId) -> {ok, Pid} | {error, invalid_bot_id}`
- `set_initial_position(Pid, Coord) -> ok | {error, Reason}`
- `get_current_position(Pid) -> {ok, Coord} | {error, no_position}`
- `goto(Pid, Source, Destination) -> {ok, started, Path} | {error, Reason}`
- `get_state(Pid) -> {ok, StateMap}`
- `stop(Pid) -> ok`

### reservation_table
- `start_link() -> {ok, Pid}`
- `reserve(BotId, Path) -> {ok, reserved} | {error, {conflict, Coords} | Reason}`
- `release(BotId, Path) -> {ok, released} | {error, not_owner | Reason}`
- `is_reserved(Coord) -> {ok, false} | {ok, {true, BotId}}`
- `get_state() -> {ok, #{Coord => BotId}}`
- `stop() -> ok`

### mnesia_store
- `setup() -> ok` — start Mnesia, create the table (idempotent)
- `reset() -> ok` — clear the table (used by tests)
- `reserve/2`, `release/2`, `is_reserved/1`, `get_state/0` — same shapes as `reservation_table`, run inside `mnesia:transaction/1`

### path_planner
- `plan(Source, Destination, Options) -> {ok, Type, Path} | {error, Reason}`

### nav_orchestrator
- `start() -> {ok, started}` — boots `nav_sup`
- `add_bot(BotId, StartCoord)` / `move_bot(BotId, Destination)` /
  `get_bot_state(BotId)` / `get_reservations()`

## Coordinates and Bot IDs

- Coords: `{X, Y}` where X, Y are non-negative integers.
- Bot IDs: atoms internally (e.g. `bot_1`); strings over HTTP.

## Project layout

```
mini_bot_manager/
├── rebar.config              build config + deps
├── src/
│   ├── bot_app.app.src       app resource template
│   ├── bot_app.erl           OTP application module
│   ├── nav_sup.erl           supervisor
│   ├── bot_manager.erl
│   ├── navigator_agent.erl
│   ├── path_planner.erl
│   ├── reservation_table.erl
│   ├── mnesia_store.erl
│   ├── nav_orchestrator.erl
│   ├── bot_http_api.erl      Cowboy router + JSON helpers
│   ├── bot_handler.erl       POST /bots, GET /bots/:id
│   ├── bot_move_handler.erl  POST /bots/:id/move
│   └── reservation_handler.erl  GET /reservations
├── test/                     EUnit suites
└── _build/                   rebar3 output (gitignored)
```

## Architecture notes

- **Windowed path planning**: navigators reserve a small path window at a time
  and replan when each window completes. This bounds reservation scope and
  enables dynamic replanning around other bots.
- **Atomic reservation**: if any coordinate in a path conflicts, the whole
  reservation fails. Mnesia transactions provide the atomicity.
- **Async movement**: `goto` returns immediately after reserving the first
  window; stepping happens via `erlang:send_after(_, self(), next_step)` self-
  messages on the navigator process. HTTP responses don't block on movement.
- **Crash resilience**: `reservation_table` state is in Mnesia, not in the
  gen_server. A crash + supervisor restart leaves reservations intact.
- **Handlers are translators**: HTTP handlers do parsing/serialization only.
  All logic lives in `bot_manager`/`navigator_agent`/`reservation_table`. A
  second front-end (gRPC, CLI) would reuse all of it.

## Known issues

- `nav_orchestrator_tests:move_nonexistent_bot_test_` expects
  `{error, bot_not_found}` but `bot_manager:move/2` returns
  `{error, bot_not_initialized}`. Test/code mismatch.
- `deadlock_simulation_tests` calls `bot_manager:move/3`; only `/2` exists.
  Suite is currently cancelled.
