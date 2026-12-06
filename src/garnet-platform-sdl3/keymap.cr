module Garnet::Platform
  # Translates SDL3 USB-HID scancodes, modifier bitmasks, and mouse button
  # indices to backend-neutral `Garnet::Input` types.
  module SDL3KeyMap
    alias K = Garnet::Input::Key

    SCANCODE_MAP = {
        4 => K::A,
        5 => K::B,
        6 => K::C,
        7 => K::D,
        8 => K::E,
        9 => K::F,
       10 => K::G,
       11 => K::H,
       12 => K::I,
       13 => K::J,
       14 => K::K,
       15 => K::L,
       16 => K::M,
       17 => K::N,
       18 => K::O,
       19 => K::P,
       20 => K::Q,
       21 => K::R,
       22 => K::S,
       23 => K::T,
       24 => K::U,
       25 => K::V,
       26 => K::W,
       27 => K::X,
       28 => K::Y,
       29 => K::Z,
       30 => K::Num1,
       31 => K::Num2,
       32 => K::Num3,
       33 => K::Num4,
       34 => K::Num5,
       35 => K::Num6,
       36 => K::Num7,
       37 => K::Num8,
       38 => K::Num9,
       39 => K::Num0,
       40 => K::Enter,
       41 => K::Escape,
       42 => K::Backspace,
       43 => K::Tab,
       44 => K::Space,
       45 => K::Minus,
       46 => K::Equal,
       47 => K::LeftBracket,
       48 => K::RightBracket,
       49 => K::Backslash,
       51 => K::Semicolon,
       52 => K::Apostrophe,
       53 => K::GraveAccent,
       54 => K::Comma,
       55 => K::Period,
       56 => K::Slash,
       57 => K::CapsLock,
       58 => K::F1,
       59 => K::F2,
       60 => K::F3,
       61 => K::F4,
       62 => K::F5,
       63 => K::F6,
       64 => K::F7,
       65 => K::F8,
       66 => K::F9,
       67 => K::F10,
       68 => K::F11,
       69 => K::F12,
       70 => K::PrintScreen,
       71 => K::ScrollLock,
       72 => K::Pause,
       73 => K::Insert,
       74 => K::Home,
       75 => K::PageUp,
       76 => K::Delete,
       77 => K::End,
       78 => K::PageDown,
       79 => K::Right,
       80 => K::Left,
       81 => K::Down,
       82 => K::Up,
       83 => K::NumLock,
       84 => K::KpDivide,
       85 => K::KpMultiply,
       86 => K::KpSubtract,
       87 => K::KpAdd,
       88 => K::KpEnter,
       89 => K::Kp1,
       90 => K::Kp2,
       91 => K::Kp3,
       92 => K::Kp4,
       93 => K::Kp5,
       94 => K::Kp6,
       95 => K::Kp7,
       96 => K::Kp8,
       97 => K::Kp9,
       98 => K::Kp0,
       99 => K::KpDecimal,
      101 => K::Menu,
      103 => K::KpEqual,
      118 => K::Menu,
      224 => K::LeftControl,
      225 => K::LeftShift,
      226 => K::LeftAlt,
      227 => K::LeftSuper,
      228 => K::RightControl,
      229 => K::RightShift,
      230 => K::RightAlt,
      231 => K::RightSuper,
    }

    def self.key(scancode : Int32) : Garnet::Input::Key
      SCANCODE_MAP[scancode]? || K::Unknown
    end

    MOD_PAIRS = {
      {SDL3::Keymod::LShift | SDL3::Keymod::RShift, Garnet::Input::Modifiers::Shift},
      {SDL3::Keymod::LCtrl | SDL3::Keymod::RCtrl, Garnet::Input::Modifiers::Control},
      {SDL3::Keymod::LAlt | SDL3::Keymod::RAlt, Garnet::Input::Modifiers::Alt},
      {SDL3::Keymod::LGui | SDL3::Keymod::RGui, Garnet::Input::Modifiers::Super},
      {SDL3::Keymod::Caps, Garnet::Input::Modifiers::CapsLock},
      {SDL3::Keymod::Num, Garnet::Input::Modifiers::NumLock},
    }

    def self.modifiers(mod : SDL3::Keymod) : Garnet::Input::Modifiers
      out_mods = Garnet::Input::Modifiers::None
      MOD_PAIRS.each { |(mask, flag)| out_mods |= flag if (mod & mask) != SDL3::Keymod::None }
      out_mods
    end

    # SDL3 numbers mouse buttons 1=Left, 2=Middle, 3=Right, 4=X1, 5=X2.
    def self.mouse_button(button : UInt8) : Garnet::Input::MouseButton?
      case button
      when 1_u8 then Garnet::Input::MouseButton::Left
      when 2_u8 then Garnet::Input::MouseButton::Middle
      when 3_u8 then Garnet::Input::MouseButton::Right
      when 4_u8 then Garnet::Input::MouseButton::Back
      when 5_u8 then Garnet::Input::MouseButton::Forward
      when 6_u8 then Garnet::Input::MouseButton::Button6
      when 7_u8 then Garnet::Input::MouseButton::Button7
      when 8_u8 then Garnet::Input::MouseButton::Button8
      end
    end
  end
end
