require "fileutils"

# bin/setup drops and rebuilds the workspace databases; a spec run that starts
# meanwhile purges the test database mid-load and breaks both.
module SetupLock
  # Lives in the workspace root, like its databases (config/database.yml), so agent worktrees see it.
  PATH = File.join(File.expand_path("..", __dir__).sub(%r{/\.claude/worktrees/[^/]+\z}, ""), "tmp", "setup.pid")

  def self.hold(path: PATH)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, Process.pid.to_s)
    yield
  ensure
    FileUtils.rm_f(path)
  end

  def self.held?(path: PATH)
    pid = File.read(path).to_i
    return false unless pid.positive?
    Process.kill(0, pid)
    true
  rescue Errno::ENOENT, Errno::ESRCH
    false
  rescue Errno::EPERM
    true
  end
end
