-module(send).
-export([main/0]).
echo(_, 0) -> ok;
echo(To, N) -> receive {ping, L} -> To ! {pong, hd(L)}, echo(To, N - 1) end.
loop(_, _, 0, T) -> T;
loop(P, D, N, T) -> P ! {ping, D}, receive {pong, X} -> loop(P, D, N - 1, T + X) end.
run(Size, Rounds) ->
    Self = self(),
    D = [I || I <- lists:seq(1, Size)],
    P = spawn(fun() -> echo(Self, Rounds) end),
    S = erlang:monotonic_time(nanosecond),
    T = loop(P, D, Rounds, 0),
    E = erlang:monotonic_time(nanosecond) - S,
    io:format("~p ~p ~p~n", [Size, E div Rounds, T]).
main() -> run(1, 20000), run(1, 50000), run(100, 50000), run(1000, 50000), run(10000, 20000), run(100000, 2000), halt().
