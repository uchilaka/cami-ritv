# frozen_string_literal: true

# Stands in for `config` inside `Rails.application.configure`, so a spec can evaluate an
# environment file other than the one that booted. Every `config.a.b = value` is stored
# under "a.b"; any other call (`after_initialize`, `hosts <<`, ...) returns a child
# recorder and is otherwise ignored, so the running app's configuration is never touched.
#
# A BasicObject, so that no inherited method (`logger`, `hash`, `display`, ...) answers a
# config call before method_missing can record it.
class ConfigRecorder < BasicObject
  attr_reader :assignments

  def initialize(path = nil, assignments = {})
    @path = path
    @assignments = assignments
  end

  def config = self

  def method_missing(name, *args, &)
    key = [@path, name.to_s.delete_suffix('=')].compact.join('.')
    return @assignments[key] = args.first if name.end_with?('=')

    ::ConfigRecorder.new(key, @assignments)
  end

  def respond_to_missing?(*) = true
end
