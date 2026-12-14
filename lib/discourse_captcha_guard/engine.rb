# frozen_string_literal: true

module ::DiscourseCaptchaGuard
  class Engine < ::Rails::Engine
    engine_name PLUGIN_NAME
    isolate_namespace DiscourseCaptchaGuard
    config.autoload_paths << File.join(config.root, "lib")
  end
end
