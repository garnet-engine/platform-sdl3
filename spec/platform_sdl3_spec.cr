require "spec"
require "../src/garnet-platform-sdl3"

describe Garnet::Platform::SDL3Host do
  it "maps SDL3 scancodes, modifiers, and mouse buttons to neutral Input types" do
    Garnet::Platform::SDL3KeyMap.key(4).should eq Garnet::Input::Key::A
    Garnet::Platform::SDL3KeyMap.key(40).should eq Garnet::Input::Key::Enter
    Garnet::Platform::SDL3KeyMap.key(227).should eq Garnet::Input::Key::LeftSuper
    Garnet::Platform::SDL3KeyMap.key(0).should eq Garnet::Input::Key::Unknown

    mods = Garnet::Platform::SDL3KeyMap.modifiers(SDL3::Keymod::LShift | SDL3::Keymod::LGui | SDL3::Keymod::Caps)
    mods.shift?.should be_true
    mods.super?.should be_true
    mods.caps_lock?.should be_true
    mods.control?.should be_false

    Garnet::Platform::SDL3KeyMap.mouse_button(1_u8).should eq Garnet::Input::MouseButton::Left
    Garnet::Platform::SDL3KeyMap.mouse_button(2_u8).should eq Garnet::Input::MouseButton::Middle
    Garnet::Platform::SDL3KeyMap.mouse_button(3_u8).should eq Garnet::Input::MouseButton::Right
  end

  it "opens an SDL3Window implementing Garnet::Platform::Window" do
    options = Garnet::Platform::WindowOptions.new(width: 240, height: 180, title: "SDL3 Host Spec", visible: false)
    Garnet::Platform::SDL3Host.open(options) do |window|
      window.host_kind.should eq Garnet::Platform::HostKind::SDL3
      window.logical_size.should eq({240, 180})
      window.closed?.should be_false
      window.wake_events
      window.poll_events.should be_true
      window.close_requested = true
      # Delayed titlebar actions must not touch an already destroyed SDL window.
      window.toggle_maximize
      window.minimize
      window.closed?.should be_true
    end
  end

  {% if flag?(:darwin) %}
    it "exposes a configured CAMetalLayer when opened with GraphicsAPI::Metal on macOS" do
      next if ENV["SDL_VIDEODRIVER"]? == "dummy"
      options = Garnet::Platform::WindowOptions.new(
        width: 160, height: 120, title: "SDL3 Metal Host Spec", visible: false,
        graphics_api: Garnet::Platform::GraphicsAPI::Metal,
      )
      Garnet::Platform::SDL3Host.open(options) do |window|
        handles = window.native_handles
        handles.metal_layer.null?.should be_false
        handles.ns_window.null?.should be_false
        fb_w, fb_h = window.framebuffer_size
        window.sync_metal_layer(fb_w, fb_h, window.content_scale[0].to_f64)
      end
    end
  {% end %}
end
