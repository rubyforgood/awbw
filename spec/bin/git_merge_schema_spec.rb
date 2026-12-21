require "rails_helper"
require "open3"
require "tmpdir"

RSpec.describe "bin/git-merge-schema" do
  around { |example| Dir.mktmpdir { |dir| @dir = dir; example.run } }

  def schema(version, *tables)
    body = tables.map { |table| "  create_table \"#{table}\" do |t|\n    t.string \"name\"\n  end\n" }.join("\n")
    "ActiveRecord::Schema[8.1].define(version: #{version}) do\n#{body}end\n"
  end

  def git(*args)
    Open3.capture2e("git", "-c", "user.name=Test", "-c", "user.email=test@example.com", *args, chdir: @dir)
  end

  def commit_schema(contents)
    File.write(File.join(@dir, "schema.rb"), contents)
    git("add", ".")
    git("commit", "-m", "schema")
  end

  def merge(ours:, theirs:)
    git("init", "-b", "main")
    git("config", "merge.rails_schema.driver", "#{Rails.root.join("bin/git-merge-schema")} %O %A %B")
    File.write(File.join(@dir, ".gitattributes"), "schema.rb merge=rails_schema\n")
    commit_schema(schema("2026_12_01_101010", "events", "people", "workshops"))
    git("switch", "-c", "theirs")
    commit_schema(theirs)
    git("switch", "main")
    commit_schema(ours)
    _, status = git("merge", "theirs", "--no-edit")
    [ status, File.read(File.join(@dir, "schema.rb")) ]
  end

  it "keeps the newer version when both branches add a migration" do
    status, merged = merge(
      ours: schema("2026_12_20_090807", "addresses", "events", "people", "workshops"),
      theirs: schema("2026_12_15_021626", "events", "people", "workshops", "zones")
    )

    expect(status).to be_success
    expect(merged).to eq(schema("2026_12_20_090807", "addresses", "events", "people", "workshops", "zones"))
  end

  it "takes the other branch's version when that one is newer" do
    status, merged = merge(
      ours: schema("2026_12_15_021626", "addresses", "events", "people", "workshops"),
      theirs: schema("2026_12_20_090807", "events", "people", "workshops", "zones")
    )

    expect(status).to be_success
    expect(merged).to include("define(version: 2026_12_20_090807)")
  end

  it "still stops on a real conflict" do
    status, merged = merge(
      ours: schema("2026_12_20_090807", "events", "people", "workshops").sub("t.string", "t.text"),
      theirs: schema("2026_12_15_021626", "events", "people", "workshops").sub("t.string", "t.integer")
    )

    expect(status).not_to be_success
    expect(merged).to include("<<<<<<<", "t.text", "t.integer")
    expect(merged.scan("define(version:").size).to eq(1)
  end
end
