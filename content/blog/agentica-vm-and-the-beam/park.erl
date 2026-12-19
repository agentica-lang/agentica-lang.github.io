-module(park).
-export([main/1]).
wait(C) -> atomics:add(C, 1, 1), receive go -> ok after 600000 -> ok end.
until(C, N) -> case atomics:get(C, 1) of N -> ok; _ -> timer:sleep(5), until(C, N) end.
main([N0]) ->
    N = list_to_integer(N0), C = atomics:new(1, []),
    Ps = [spawn(fun() -> wait(C) end) || _ <- lists:seq(1, N)],
    until(C, N), timer:sleep(100),
    {ok, F} = file:open("/proc/self/status", [read]), {ok, T} = file:read(F, 4096),
    [R] = [L || L <- string:split(T, "\n", all), string:prefix(L, "VmRSS") =/= nomatch],
    io:format("~s tasks=~p~n", [R, length(Ps)]), halt().
