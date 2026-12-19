struct Pair
  ping: Channel[List[Int]]
  pong: Channel[Int]
  rounds: Int
end

def echo(p: Pair) -> Int
  n = 0
  while n < p.rounds
    case p.ping.recv(60000)
      ok(v) ->
        _ = p.pong.send(v[0], 60000)
        n += 1
      error(_) -> return -1
    end
  end
  n
end

def run(size: Int, rounds: Int) -> Void
  data = (0...size).to_a.map do |i| i + 1 end
  p = Pair(ping: Channel.new(1), pong: Channel.new(1), rounds: rounds)
  worker = Task.spawn(&echo, p)
  total = 0
  start = Time.monotonic_ns
  for _ in 1..rounds
    _ = p.ping.send(data, 60000)
    total += p.pong.recv(60000).unwrap!
  end
  spent = Time.monotonic_ns - start
  _ = Task.await(worker)
  puts("#{size} #{spent / rounds} #{total}")
end

def main() -> Void
  run(1, 20000)
  run(1, 50000)
  run(100, 50000)
  run(1000, 50000)
  run(10000, 20000)
  run(100000, 2000)
end
