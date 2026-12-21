require "rails_helper"

RSpec.describe SetupLock do
  let(:path) { Rails.root.join("tmp", "setup_lock_spec_#{Process.pid}.pid").to_s }

  after { FileUtils.rm_f(path) }

  describe ".held?" do
    it "is false with no lock file" do
      expect(described_class.held?(path:)).to be(false)
    end

    it "is true while a running process holds the lock" do
      File.write(path, Process.pid.to_s)

      expect(described_class.held?(path:)).to be(true)
    end

    it "is false when the process that wrote the lock has exited" do
      pid = Process.spawn("true")
      Process.wait(pid)
      File.write(path, pid.to_s)

      expect(described_class.held?(path:)).to be(false)
    end

    it "is false when the lock file is empty" do
      File.write(path, "")

      expect(described_class.held?(path:)).to be(false)
    end
  end

  describe ".hold" do
    it "holds the lock while the block runs and releases it after" do
      held_inside = nil

      described_class.hold(path:) { held_inside = described_class.held?(path:) }

      expect(held_inside).to be(true)
      expect(File.exist?(path)).to be(false)
    end

    it "releases the lock when the block raises" do
      expect { described_class.hold(path:) { raise "boom" } }.to raise_error("boom")

      expect(File.exist?(path)).to be(false)
    end
  end
end
