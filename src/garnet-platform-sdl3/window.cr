{% if flag?(:darwin) %}
  @[Link("objc")]
  @[Link(framework: "QuartzCore")]
  @[Link(framework: "CoreGraphics")]
  lib LibSDL3MetalLayer
    struct CGSize
      width : Float64
      height : Float64
    end

    fun selector = sel_registerName(name : UInt8*) : Void*
    fun color_space_create = CGColorSpaceCreateWithName(name : Void*) : Void*
    fun color_space_release = CGColorSpaceRelease(space : Void*) : Void
  end
{% end %}

module Garnet::Platform
  # Desktop `Window` backed by SDL3 (`sdl3.cr`). Supports OpenGL, Metal
  # (`SDL_Metal_CreateView`), Vulkan (`SDL_Vulkan_CreateSurface`), and D3D12
  # (`HWND`), plus IME composition, native tablet pens, file drops, and cursors.
  class SDL3Window < Window
    getter window : SDL3::Window
    @gl_context : SDL3::GLContext? = nil
    @metal_view : SDL3::MetalView? = nil
    @metal_layer : Void* = Pointer(Void).null
    @wake_event_type : UInt32
    @queued = Deque(LibSDL3::Event).new
    @cursors = {} of Garnet::Input::Cursor => SDL3::Cursor
    @cursor_hidden = false
    @close_requested = false
    @closed = false
    @pending_drops = [] of String
    @drop_pos = {0_f32, 0_f32}
    @pen_active = false
    @pen_eraser = false
    @pen_pressure = 0_f32
    @pen_tilt_x = 0_f32
    @pen_tilt_y = 0_f32
    @last_metal_size = {0, 0, 0.0}

    def initialize(options : WindowOptions, @wake_event_type : UInt32)
      configure_gl_attributes if options.graphics_api.open_gl?
      @window = SDL3::Window.new(options.title, options.width, options.height, build_flags(options))
      begin
        @window.min_size = options.min_size if options.min_size
        @window.start_text_input
        if options.graphics_api.open_gl?
          @gl_context = SDL3::GLContext.new(@window)
          SDL3::GLContext.swap_interval = options.vsync ? 1 : 0
        elsif options.graphics_api.metal?
          setup_metal_view(options.vsync)
        end
      rescue ex
        close
        raise ex
      end
    end

    def host_kind : HostKind
      HostKind::SDL3
    end

    def poll_events(& : WindowEvent ->) : Bool
      return false if @closed
      until @queued.empty?
        translate(@queued.shift) { |event| yield event }
      end
      while raw = SDL3.poll_event
        translate(raw) { |event| yield event }
      end
      !closed?
    end

    def wait_events(timeout : Time::Span) : Nil
      return if @closed || !@queued.empty?
      if ev = SDL3.wait_event_timeout(timeout)
        @queued << ev
      end
    end

    def wake_events : Nil
      return if @closed || @wake_event_type == 0_u32
      SDL3.push_user_event(@wake_event_type, @window.id)
    end

    def framebuffer_size : Tuple(Int32, Int32)
      @window.size_in_pixels
    end

    def logical_size : Tuple(Int32, Int32)
      @window.size
    end

    def focused? : Bool
      @window.flags.input_focus?
    end

    def iconified? : Bool
      @window.flags.minimized?
    end

    def close_requested? : Bool
      @close_requested
    end

    def close_requested=(close_requested : Bool)
      @close_requested = close_requested
    end

    def closed? : Bool
      @closed || @close_requested || @window.closed?
    end

    def title=(title : String)
      @window.title = title
    end

    def visible=(visible : Bool)
      visible ? @window.show : @window.hide
    end

    def cursor=(cursor : Garnet::Input::Cursor)
      if cursor.hidden?
        LibSDL3.hide_cursor unless @cursor_hidden
        @cursor_hidden = true
        return
      end
      if @cursor_hidden
        LibSDL3.show_cursor
        @cursor_hidden = false
      end
      sdl_cursor = @cursors[cursor] ||= SDL3::Cursor.new(map_cursor(cursor))
      sdl_cursor.apply
    end

    def clipboard : String?
      SDL3.clipboard
    end

    def clipboard=(clipboard : String)
      SDL3.clipboard = clipboard
    end

    def query_modifiers : Garnet::Input::Modifiers
      SDL3KeyMap.modifiers(SDL3.mod_state)
    end

    def mode=(mode : WindowMode) : WindowMode
      case mode
      in .windowed?
        @window.fullscreen = false
        @window.bordered = true
      in .fullscreen?
        @window.fullscreen = true
      in .borderless?
        @window.fullscreen = false
        @window.bordered = false
      end
      mode
    end

    def pointer_lock=(locked : Bool) : Bool
      @window.relative_mouse_mode = locked
    end

    def toggle_maximize : Nil
      return if @closed
      if @window.flags.maximized?
        @window.restore
      else
        @window.maximize
      end
    end

    def minimize : Nil
      @window.minimize unless @closed
    end

    def text_input_rect=(rect : Tuple(Int32, Int32, Int32, Int32)?) : Nil
      @window.text_input_area = rect
    end

    def native_handles : NativeHandles
      NativeHandles.new(
        ns_window: @window.pointer_property(SDL3::PROP_WINDOW_COCOA_WINDOW),
        metal_layer: @metal_layer,
        hwnd: @window.pointer_property(SDL3::PROP_WINDOW_WIN32_HWND),
        hinstance: @window.pointer_property(SDL3::PROP_WINDOW_WIN32_INSTANCE),
        wl_display: @window.pointer_property(SDL3::PROP_WINDOW_WAYLAND_DISP),
        wl_surface: @window.pointer_property(SDL3::PROP_WINDOW_WAYLAND_SURF),
        vulkan_extensions: SDL3.vulkan_instance_extensions,
      )
    end

    def sync_metal_layer(width : Int32, height : Int32, scale : Float64) : Nil
      {% if flag?(:darwin) %}
        return if @closed || @metal_layer.null? || width <= 0 || height <= 0
        key = {width, height, scale}
        return if @last_metal_size == key
        @last_metal_size = key
        send_msg = LibC.dlsym(Pointer(Void).new(-2_i64.unsafe_as(UInt64)), "objc_msgSend")
        if scale > 0.0
          Proc(Void*, Void*, Float64, Nil).new(send_msg, Pointer(Void).null).call(
            @metal_layer, LibSDL3MetalLayer.selector("setContentsScale:"), scale
          )
        end
        size = LibSDL3MetalLayer::CGSize.new(width: width.to_f64, height: height.to_f64)
        Proc(Void*, Void*, LibSDL3MetalLayer::CGSize, Nil).new(send_msg, Pointer(Void).null).call(
          @metal_layer, LibSDL3MetalLayer.selector("setDrawableSize:"), size
        )
      {% end %}
    end

    def make_gl_context_current : Nil
      ctx = @gl_context || raise UnsupportedError.new("SDL3 window was not created with GraphicsAPI::OpenGL")
      ctx.make_current(@window)
    end

    def detach_gl_context : Nil
      SDL3::GLContext.detach(@window) if @gl_context
    end

    def swap_gl_buffers : Nil
      raise UnsupportedError.new("SDL3 window was not created with GraphicsAPI::OpenGL") unless @gl_context
      @window.swap_gl_buffers
    end

    def gl_swap_interval=(interval : Int32) : Int32
      SDL3::GLContext.swap_interval = interval
    end

    def create_vulkan_surface(instance : Void*) : UInt64
      @window.create_vulkan_surface(instance)
    end

    def close : Nil
      return if @closed
      @closed = true
      @cursors.each_value(&.close)
      @cursors.clear
      @gl_context.try &.close
      @gl_context = nil
      @metal_view.try &.close
      @metal_view = nil
      @metal_layer = Pointer(Void).null
      @window.close if @window
    end

    private def build_flags(options : WindowOptions) : SDL3::WindowFlags
      flags = SDL3::WindowFlags::HighPixelDensity
      flags |= SDL3::WindowFlags::Hidden unless options.visible
      flags |= SDL3::WindowFlags::Resizable if options.resizable
      flags |= SDL3::WindowFlags::Borderless if options.unified_titlebar && {% if flag?(:darwin) %}false{% else %}true{% end %}
      case options.graphics_api
      in .open_gl? then flags |= SDL3::WindowFlags::OpenGL
      in .metal?   then flags |= SDL3::WindowFlags::Metal
      in .vulkan?  then flags |= SDL3::WindowFlags::Vulkan
      in .none?, GraphicsAPI::D3D12
        # No extra SDL window flag needed for D3D12 or headless/none.
      end
      flags
    end

    private def configure_gl_attributes : Nil
      SDL3.gl_set_attribute(SDL3::GLAttr::ContextMajorVersion, 3)
      SDL3.gl_set_attribute(SDL3::GLAttr::ContextMinorVersion, 3)
      SDL3.gl_set_attribute(SDL3::GLAttr::ContextProfileMask, SDL3::GL_CONTEXT_PROFILE_CORE)
      {% if flag?(:darwin) %}
        SDL3.gl_set_attribute(SDL3::GLAttr::ContextFlags, SDL3::GL_CONTEXT_FORWARD_COMPAT_FLAG)
      {% end %}
      SDL3.gl_set_attribute(SDL3::GLAttr::DoubleBuffer, 1)
    end

    private def setup_metal_view(vsync : Bool) : Nil
      {% if flag?(:darwin) %}
        view = SDL3::MetalView.new(@window)
        @metal_view = view
        @metal_layer = view.layer
        return if @metal_layer.null?
        send_msg = LibC.dlsym(Pointer(Void).new(-2_i64.unsafe_as(UInt64)), "objc_msgSend")
        # MTLPixelFormatBGRA8Unorm_sRGB = 81
        Proc(Void*, Void*, UInt64, Nil).new(send_msg, Pointer(Void).null).call(
          @metal_layer, LibSDL3MetalLayer.selector("setPixelFormat:"), 81_u64
        )
        Proc(Void*, Void*, Bool, Nil).new(send_msg, Pointer(Void).null).call(
          @metal_layer, LibSDL3MetalLayer.selector("setFramebufferOnly:"), true
        )
        Proc(Void*, Void*, Bool, Nil).new(send_msg, Pointer(Void).null).call(
          @metal_layer, LibSDL3MetalLayer.selector("setOpaque:"), true
        )
        Proc(Void*, Void*, Bool, Nil).new(send_msg, Pointer(Void).null).call(
          @metal_layer, LibSDL3MetalLayer.selector("setDisplaySyncEnabled:"), vsync
        )
        sym = LibC.dlsym(Pointer(Void).new(-2_i64.unsafe_as(UInt64)), "kCGColorSpaceSRGB")
        unless sym.null?
          cs = LibSDL3MetalLayer.color_space_create(sym.as(Void**).value)
          unless cs.null?
            Proc(Void*, Void*, Void*, Nil).new(send_msg, Pointer(Void).null).call(
              @metal_layer, LibSDL3MetalLayer.selector("setColorspace:"), cs
            )
            LibSDL3MetalLayer.color_space_release(cs)
          end
        end
        fb_w, fb_h = framebuffer_size
        sync_metal_layer(fb_w, fb_h, @window.display_scale.to_f64)
      {% else %}
        raise UnsupportedError.new("Metal windows require macOS")
      {% end %}
    end

    private def map_cursor(cursor : Garnet::Input::Cursor) : SDL3::SystemCursor
      case cursor
      in .arrow?, .hidden?   then SDL3::SystemCursor::Default
      in .hand?              then SDL3::SystemCursor::Pointer
      in .text?              then SDL3::SystemCursor::Text
      in .crosshair?         then SDL3::SystemCursor::Crosshair
      in .resize_horizontal? then SDL3::SystemCursor::EwResize
      in .resize_vertical?   then SDL3::SystemCursor::NsResize
      in .move?              then SDL3::SystemCursor::Move
      in .forbidden?         then SDL3::SystemCursor::NotAllowed
      end
    end

    private def translate(ev : LibSDL3::Event, & : WindowEvent ->) : Nil
      case ev.type
      when SDL3::EventType::QUIT, SDL3::EventType::WINDOW_CLOSE_REQUESTED
        @close_requested = true
        yield WindowEvent.close_requested
      when SDL3::EventType::WINDOW_FOCUS_GAINED then yield WindowEvent.focus(true)
      when SDL3::EventType::WINDOW_FOCUS_LOST   then yield WindowEvent.focus(false)
      when SDL3::EventType::WINDOW_MOUSE_ENTER  then yield WindowEvent.cursor_enter(true)
      when SDL3::EventType::WINDOW_MOUSE_LEAVE  then yield WindowEvent.cursor_enter(false)
      when SDL3::EventType::WINDOW_RESIZED, SDL3::EventType::WINDOW_PIXEL_SIZE_CHANGED
        lw, lh = logical_size
        fb_w, fb_h = framebuffer_size
        yield WindowEvent.resize(lw, lh, fb_w, fb_h)
      else
        translate_input(ev) { |out_ev| yield out_ev }
      end
    end

    private def translate_input(ev : LibSDL3::Event, & : WindowEvent ->) : Nil
      case ev.type
      when SDL3::EventType::KEY_DOWN, SDL3::EventType::KEY_UP
        translate_key(ev.key) { |out_ev| yield out_ev }
      when SDL3::EventType::TEXT_INPUT
        ptr = ev.text.text
        yield WindowEvent.text(String.new(ptr)) unless ptr.null?
      when SDL3::EventType::TEXT_EDITING
        ptr = ev.edit.text
        text = ptr.null? ? "" : String.new(ptr)
        yield WindowEvent.text_editing(text, ev.edit.start, ev.edit.length)
      when SDL3::EventType::MOUSE_MOTION
        m = ev.motion
        yield WindowEvent.mouse_move(m.x, m.y, m.xrel, m.yrel, current_pointer)
      when SDL3::EventType::MOUSE_BUTTON_DOWN, SDL3::EventType::MOUSE_BUTTON_UP
        translate_mouse_button(ev.button) { |out_ev| yield out_ev }
      when SDL3::EventType::MOUSE_WHEEL
        translate_wheel(ev.wheel) { |out_ev| yield out_ev }
      else
        translate_drop_or_pen(ev) { |out_ev| yield out_ev }
      end
    end

    private def translate_key(k : LibSDL3::KeyboardEvent, & : WindowEvent ->) : Nil
      transition = if !k.down
                     Garnet::Input::Transition::Release
                   elsif k.repeat
                     Garnet::Input::Transition::Repeat
                   else
                     Garnet::Input::Transition::Press
                   end
      yield WindowEvent.key(SDL3KeyMap.key(k.scancode), transition, SDL3KeyMap.modifiers(SDL3::Keymod.new(k.mod)))
    end

    private def translate_mouse_button(b : LibSDL3::MouseButtonEvent, & : WindowEvent ->) : Nil
      button = SDL3KeyMap.mouse_button(b.button) || return
      mods = SDL3KeyMap.modifiers(SDL3.mod_state)
      yield WindowEvent.mouse_button(button, b.down, b.x, b.y, mods, current_pointer)
    end

    private def translate_wheel(w : LibSDL3::MouseWheelEvent, & : WindowEvent ->) : Nil
      sign = w.direction == SDL3::MOUSEWHEEL_FLIPPED ? -1_f32 : 1_f32
      yield WindowEvent.mouse_scroll(w.mouse_x, w.mouse_y, w.x * sign, w.y * sign)
    end

    private def translate_drop_or_pen(ev : LibSDL3::Event, & : WindowEvent ->) : Nil
      case ev.type
      when SDL3::EventType::DROP_BEGIN
        @pending_drops.clear
      when SDL3::EventType::DROP_POSITION
        @drop_pos = {ev.drop.x, ev.drop.y}
      when SDL3::EventType::DROP_FILE
        ptr = ev.drop.data
        @pending_drops << String.new(ptr) unless ptr.null?
        @drop_pos = {ev.drop.x, ev.drop.y}
      when SDL3::EventType::DROP_COMPLETE
        unless @pending_drops.empty?
          paths = @pending_drops.dup
          @pending_drops.clear
          yield WindowEvent.drop_files(paths, @drop_pos[0], @drop_pos[1])
        end
      else
        translate_pen(ev) { |out_ev| yield out_ev }
      end
    end

    private def translate_pen(ev : LibSDL3::Event, & : WindowEvent ->) : Nil
      case ev.type
      when SDL3::EventType::PEN_PROXIMITY_IN
        @pen_active = true
      when SDL3::EventType::PEN_PROXIMITY_OUT
        @pen_active = false
        @pen_pressure = 0_f32
        yield WindowEvent.mouse_move(0_f32, 0_f32, 0_f32, 0_f32,
          Garnet::Input::PointerInfo.pen(0_f32, @pen_tilt_x, @pen_tilt_y, eraser: @pen_eraser, in_range: false))
      when SDL3::EventType::PEN_AXIS
        apply_pen_axis(ev.paxis)
        yield WindowEvent.mouse_move(ev.paxis.x, ev.paxis.y, 0_f32, 0_f32, current_pointer)
      when SDL3::EventType::PEN_MOTION
        @pen_active = true
        @pen_eraser = (ev.pmotion.pen_state & SDL3::PEN_INPUT_ERASER_TIP) != 0
        yield WindowEvent.mouse_move(ev.pmotion.x, ev.pmotion.y, 0_f32, 0_f32, current_pointer)
      when SDL3::EventType::PEN_DOWN, SDL3::EventType::PEN_UP
        @pen_active = true
        @pen_eraser = ev.ptouch.eraser
        @pen_pressure = ev.ptouch.down ? {@pen_pressure, 0.01_f32}.max : 0_f32
        yield WindowEvent.mouse_button(Garnet::Input::MouseButton::Left, ev.ptouch.down,
          ev.ptouch.x, ev.ptouch.y, query_modifiers, current_pointer)
      end
    end

    private def apply_pen_axis(axis : LibSDL3::PenAxisEvent) : Nil
      @pen_active = true
      @pen_eraser = (axis.pen_state & SDL3::PEN_INPUT_ERASER_TIP) != 0
      case axis.axis
      when SDL3::PenAxis::Pressure.value then @pen_pressure = axis.value
      when SDL3::PenAxis::XTilt.value    then @pen_tilt_x = axis.value
      when SDL3::PenAxis::YTilt.value    then @pen_tilt_y = axis.value
      end
    end

    private def current_pointer : Garnet::Input::PointerInfo
      return Garnet::Input::PointerInfo::MOUSE unless @pen_active
      Garnet::Input::PointerInfo.pen(@pen_pressure, @pen_tilt_x, @pen_tilt_y, eraser: @pen_eraser, in_range: true)
    end
  end

  # Scoped `WindowHost` opening an `SDL3Window` inside an `SDL3.run` session.
  class SDL3Host
    include WindowHost

    def self.open(options : WindowOptions, & : SDL3Window ->)
      SDL3.run do
        wake_type = SDL3.register_events
        window = SDL3Window.new(options, wake_type)
        begin
          yield window
        ensure
          window.close
        end
      end
    end

    def open(options : WindowOptions, & : Window ->)
      SDL3Host.open(options) { |window| yield window }
    end
  end
end
