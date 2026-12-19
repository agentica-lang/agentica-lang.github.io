%% How much memory does a process that waits for a message take?
%%
%% Starts COUNT processes that wait, then prints the resident memory of the
%% whole program. Run it with two counts and divide the difference.
%%
%% Run: erlc park.erl && erl -noshell -run park main COUNT

-module(park).
-export([main/1]).

main([CountArg]) ->
    Count = list_to_integer(CountArg),
    Started = atomics:new(1, []),

    Processes = [spawn(fun() -> wait(Started) end)
                 || _ <- lists:seq(1, Count)],
    wait_until_started(Started, Count),
    timer:sleep(100),

    io:format("~s tasks=~p~n", [resident_memory(), length(Processes)]),
    halt().

%% One waiting process: nobody sends it the message.
wait(Started) ->
    atomics:add(Started, 1, 1),
    receive
        go -> ok
    after 600000 ->
        ok
    end.

wait_until_started(Started, Count) ->
    case atomics:get(Started, 1) of
        Count ->
            ok;
        _ ->
            timer:sleep(5),
            wait_until_started(Started, Count)
    end.

%% The VmRSS line that Linux gives for this program.
resident_memory() ->
    {ok, File} = file:open("/proc/self/status", [read]),
    {ok, Status} = file:read(File, 4096),
    Lines = string:split(Status, "\n", all),
    hd([Line || Line <- Lines, lists:prefix("VmRSS", Line)]).
