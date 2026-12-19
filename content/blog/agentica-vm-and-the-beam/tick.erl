%% How long does a 1 ms sleep take next to processes with a lot of live data?
%%
%% Some workers update a map without pause. The main process sleeps 1 ms,
%% 4,000 times, and notes how long each sleep really took.
%%
%% Prints: percentiles in microseconds, sleeps over 20 ms,
%% updates per ms (kops), and how long the test took in ms.
%% Run:    erlc tick.erl && erl -noshell -run tick main WORKERS ENTRIES

-module(tick).
-export([main/1]).

-define(SLEEPS, 4000).
-define(LONG_SLEEP_NS, 20000000).

%% Two flags that every process can read.
-define(GO, 1).
-define(STOP, 2).

main([WorkersArg, EntriesArg]) ->
    Workers = list_to_integer(WorkersArg),
    Entries = list_to_integer(EntriesArg),
    Flags = atomics:new(2, []),
    Main = self(),

    [spawn(fun() -> worker(Main, Flags, Entries) end)
     || _ <- lists:seq(1, Workers)],
    [receive ready -> ok end || _ <- lists:seq(1, Workers)],

    Start = erlang:monotonic_time(nanosecond),
    raise(Flags, ?GO),
    Times = sleep_times(?SLEEPS, []),
    raise(Flags, ?STOP),
    Updates = lists:sum([receive {updates, Count} -> Count end
                         || _ <- lists:seq(1, Workers)]),
    Elapsed = erlang:monotonic_time(nanosecond) - Start,

    report(Times, Updates, Elapsed div 1000000),
    halt().

%% Sleeps 1 ms, again and again, and keeps how long each sleep took.
sleep_times(0, Times) ->
    Times;
sleep_times(Left, Times) ->
    Start = erlang:monotonic_time(nanosecond),
    receive after 1 -> ok end,
    Time = erlang:monotonic_time(nanosecond) - Start,
    sleep_times(Left - 1, [Time | Times]).

%% Builds its map, waits for the start, and updates it until the stop.
worker(Main, Flags, Entries) ->
    Map = fill(#{}, 0, Entries),
    Main ! ready,
    wait_for(Flags, ?GO),
    Main ! {updates, update_until_stop(Map, 0, Entries, Flags)}.

fill(Map, Entries, Entries) ->
    Map;
fill(Map, Key, Entries) ->
    fill(Map#{Key => value(Key)}, Key + 1, Entries).

update_until_stop(Map, Count, Entries, Flags) ->
    case raised(Flags, ?STOP) of
        true ->
            Count;
        false ->
            NewMap = update(Map, Count, Entries, 1000),
            update_until_stop(NewMap, Count + 1000, Entries, Flags)
    end.

update(Map, _Count, _Entries, 0) ->
    Map;
update(Map, Count, Entries, Left) ->
    NewMap = Map#{Count rem Entries => value(Count)},
    update(NewMap, Count + 1, Entries, Left - 1).

value(Number) ->
    iolist_to_binary(["value-", integer_to_binary(Number)]).

raise(Flags, Flag) ->
    atomics:put(Flags, Flag, 1).

raised(Flags, Flag) ->
    atomics:get(Flags, Flag) =:= 1.

wait_for(Flags, Flag) ->
    case raised(Flags, Flag) of
        true ->
            ok;
        false ->
            timer:sleep(1),
            wait_for(Flags, Flag)
    end.

report(Times, Updates, ElapsedMs) ->
    Sorted = lists:sort(Times),
    Micros = fun(Rank) -> lists:nth(Rank, Sorted) div 1000 end,
    Long = length([Time || Time <- Times, Time > ?LONG_SLEEP_NS]),
    io:format("p50=~p p99=~p p999=~p max=~p over20ms=~p kops=~p ms=~p~n",
              [Micros(2001), Micros(3961), Micros(3997), Micros(4000),
               Long, Updates div ElapsedMs, ElapsedMs]).
