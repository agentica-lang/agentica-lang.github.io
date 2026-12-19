-module(tick).
-export([main/1]).
val(I) -> iolist_to_binary(["value-", integer_to_binary(I)]).
fill(M, N, N) -> M;
fill(M, I, N) -> fill(M#{I => val(I)}, I + 1, N).
step(M, I, _, 0) -> {M, I};
step(M, I, S, K) -> step(M#{I rem S => val(I)}, I + 1, S, K - 1).
churn(M, I, S, F) ->
    case atomics:get(F, 1) of
        0 -> {M2, I2} = step(M, I, S, 1000), churn(M2, I2, S, F);
        _ -> I
    end.
go(F) -> case atomics:get(F, 2) of 0 -> timer:sleep(1), go(F); _ -> ok end.
probe(0, A) -> A;
probe(N, A) ->
    S = erlang:monotonic_time(nanosecond),
    receive after 1 -> ok end,
    probe(N - 1, [erlang:monotonic_time(nanosecond) - S | A]).
main([W0, S0]) ->
    W = list_to_integer(W0), S = list_to_integer(S0), Me = self(), F = atomics:new(2, []),
    [spawn(fun() -> M = fill(#{}, 0, S), Me ! ready, Me ! {ops, begin go(F), churn(M, 0, S, F) end} end) || _ <- lists:seq(1, W)],
    [receive ready -> ok end || _ <- lists:seq(1, W)],
    B = erlang:monotonic_time(nanosecond),
    atomics:put(F, 2, 1),
    Seen = probe(4000, []),
    atomics:put(F, 1, 1),
    Ops = lists:sum([receive {ops, O} -> O end || _ <- lists:seq(1, W)]),
    Ms = (erlang:monotonic_time(nanosecond) - B) div 1000000,
    L = list_to_tuple(lists:sort(Seen)),
    Long = length([X || X <- Seen, X > 20000000]),
    G = fun(I) -> element(I, L) div 1000 end,
    io:format("p50=~p p99=~p p999=~p max=~p over20ms=~p kops=~p ms=~p~n", [G(2001), G(3961), G(3997), G(4000), Long, Ops div Ms, Ms]),
    halt().
