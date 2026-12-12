require File.expand_path('../../../../../test/test_helper', __FILE__)

class PluginTest < ActiveSupport::TestCase
  def test_plugin_registered
    assert Redmine::Plugin.installed?(:redmine_capacity)
  end
end
