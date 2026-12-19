FLAGS: ATS[String, Int] = ATS.new()

def churn(size: Int) -> Int
  state: Map[Int, String] = {}
  for i in 0...size
    state = state.put(i, "value-#{i}")
  end
  _ = FLAGS.add("ready", 1)
  i = 0
  while !FLAGS.has_key?("stop")
    for _ in 1..1000
      state = state.put(i % size, "value-#{i}")
      i += 1
    end
  end
  i + state.size
end

def main() -> Void
  workers = System.args()[0].to_i.unwrap!
  size = System.args()[1].to_i.unwrap!
  tasks = (0...workers).to_a.map do |_i| Task.spawn(&churn, size) end
  while FLAGS.get("ready").unwrap_or(0) < workers
    Task.sleep(5)
  end
  begun = Time.monotonic_ns
  seen: List[Int] = []
  for _ in 1..4000
    start = Time.monotonic_ns
    Task.sleep(1)
    seen = seen.append(Time.monotonic_ns - start)
  end
  FLAGS.put("stop", 1)
  ops = tasks.map do |t| Task.await(t) end
  ms = (Time.monotonic_ns - begun) / 1000000
  sorted = seen.sort
  puts("p50=#{sorted[2000] / 1000} p99=#{sorted[3960] / 1000} p999=#{sorted[3996] / 1000} max=#{sorted[3999] / 1000} kops=#{ops.sum / ms}")
end
