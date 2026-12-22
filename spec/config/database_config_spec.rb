require "rails_helper"

RSpec.describe "config/database.yml" do
  def database_names(folder:, port:, test_env_number: nil)
    env = ENV.to_h.merge("WORKSPACE_PORT" => port, "TEST_ENV_NUMBER" => test_env_number)
    path = File.expand_path("../../config/database.yml", __dir__)
    stub_const("ENV", env)
    allow(Rails).to receive(:root).and_return(Pathname.new(folder))
    config = ActiveSupport::ConfigurationFile.parse(path)
    [ config.dig("development", "primary", "database"), config.dig("test", "database") ]
  end

  it "names a workspace's databases after its folder, whatever its port" do
    names = [ "awbw_development_doha-v1", "awbw_test_doha-v1" ]

    expect(database_names(folder: "/workspaces/awbw/doha-v1", port: "55100")).to eq(names)
    expect(database_names(folder: "/workspaces/awbw/doha-v1", port: "63150")).to eq(names)
  end

  it "keeps a workspace's parallel test databases distinct from a similarly named workspace's" do
    parallel = database_names(folder: "/workspaces/awbw/doha-v1", port: "55100", test_env_number: "2").last
    sibling = database_names(folder: "/workspaces/awbw/doha-v12", port: "55110").last

    expect(parallel).to eq("awbw_test_doha-v1__2")
    expect(sibling).to eq("awbw_test_doha-v12")
  end

  it "shares a workspace's databases with an agent worktree inside it" do
    expect(database_names(folder: "/workspaces/awbw/doha/.claude/worktrees/agent-1", port: "55100"))
      .to eq([ "awbw_development_doha", "awbw_test_doha" ])
  end

  it "uses the plain names outside a workspace" do
    expect(database_names(folder: "/code/awbw", port: nil)).to eq([ "awbw_development", "awbw_test" ])
    expect(database_names(folder: "/code/awbw", port: nil, test_env_number: "2").last).to eq("awbw_test2")
  end
end
