require "rails_helper"
require "open3"
require "tmpdir"

RSpec.describe "bin/git-hook-dispatch" do
  around { |example| Dir.mktmpdir { |dir| @dir = File.realpath(dir); example.run } }

  let(:repo) { File.join(@dir, "repo") }

  def git(*args, chdir: repo)
    Open3.capture2e("git", "-c", "user.name=Test", "-c", "user.email=test@example.com", *args, chdir:)
  end

  def write_hook(root, message, exit_code: 0)
    FileUtils.mkdir_p(File.join(root, "bin"))
    path = File.join(root, "bin/pre-commit")
    File.write(path, "#!/bin/sh\necho '#{message}'\nexit #{exit_code}\n")
    File.chmod(0o755, path)
  end

  before do
    FileUtils.mkdir_p(repo)
    git("init", "-b", "main")
    git("commit", "--allow-empty", "-m", "first")
    FileUtils.cp(Rails.root.join("bin/git-hook-dispatch"), File.join(repo, ".git/hooks/pre-commit"))
  end

  it "runs the checked-out hook, including edits made since it was installed" do
    write_hook(repo, "original check")
    expect(git("commit", "--allow-empty", "-m", "second").first).to include("original check")

    write_hook(repo, "edited check", exit_code: 1)
    out, status = git("commit", "--allow-empty", "-m", "third")
    expect(out).to include("edited check")
    expect(status).not_to be_success
  end

  it "runs each worktree's own hook" do
    worktree = File.join(@dir, "worktree")
    git("worktree", "add", "-b", "feature", worktree)
    write_hook(repo, "main check")
    write_hook(worktree, "feature check")

    expect(git("commit", "--allow-empty", "-m", "second", chdir: worktree).first).to include("feature check")
  end

  it "says so and lets the commit through when the branch has no such hook" do
    out, status = git("commit", "--allow-empty", "-m", "second")

    expect(status).to be_success
    expect(out).to include("no executable bin/pre-commit")
  end
end
