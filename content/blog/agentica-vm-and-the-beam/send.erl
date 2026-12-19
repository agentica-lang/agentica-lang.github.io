%% What does it cost to send a list to another process and get a reply?
%%
%% Prints: length of the list, nanoseconds per round trip, sum of the replies.
%% Run:    erlc send.erl && erl -noshell -s send main

-module(send).
-export([main/0]).

main() ->
    measure(1, 20000),   % warm-up
    measure(1, 50000),
    measure(100, 50000),
    measure(1000, 50000),
    measure(10000, 20000),
    measure(100000, 2000),
    halt().

measure(Length, Rounds) ->
    Sender = self(),
    List = lists:seq(1, Length),
    Echo = spawn(fun() -> echo(Sender, Rounds) end),

    Start = erlang:monotonic_time(nanosecond),
    Sum = send_all(Echo, List, Rounds, 0),
    Elapsed = erlang:monotonic_time(nanosecond) - Start,

    io:format("~p ~p ~p~n", [Length, Elapsed div Rounds, Sum]).

%% Sends the same list each round and waits for the reply.
send_all(_Echo, _List, 0, Sum) ->
    Sum;
send_all(Echo, List, Rounds, Sum) ->
    Echo ! {ping, List},
    receive
        {pong, First} ->
            send_all(Echo, List, Rounds - 1, Sum + First)
    end.

%% Answers each list with its first number.
echo(_Sender, 0) ->
    ok;
echo(Sender, Rounds) ->
    receive
        {ping, [First | _]} ->
            Sender ! {pong, First},
            echo(Sender, Rounds - 1)
    end.
