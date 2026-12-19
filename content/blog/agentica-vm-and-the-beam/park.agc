PARKED: ATS[String, Int] = ATS.new()

def wait(gate: Channel[Int]) -> Int
  _ = PARKED.add("n", 1)
  case gate.recv(600000)
    ok(v) -> v
    error(_) -> 0
  end
end

def main() -> Void
  n = System.args()[0].to_i.unwrap!
  gate: Channel[Int] = Channel.new(1)
  tasks = (0...n).to_a.map do |_i| Task.spawn(&wait, gate) end
  while PARKED.get("n").unwrap_or(0) < n
    Task.sleep(5)
  end
  Task.sleep(100)
  lines = File.read_text("/proc/self/status").unwrap!.split("\n")
  rss = lines.filter do |l| l.start_with?("VmRSS") end
  puts("#{rss[0]} tasks=#{tasks.size}")
  System.exit(0)
end
