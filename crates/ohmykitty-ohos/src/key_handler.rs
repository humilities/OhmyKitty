//! NDK-level hardware keyboard (Bluetooth / magnetic keyboard) translation for HarmonyOS.
//!
//! Translates standard keys to VT sequences and intercepts classic Kitty `Ctrl+Shift+...`
//! shortcuts (`kitty_mod`) for tabs, splits, font zooming, and scrollback navigation.

use std::sync::atomic::{AtomicBool, Ordering};

use ohos_xcomponent_binding::{Action, KeyCode, KeyEventData};

static CTRL_DOWN: AtomicBool = AtomicBool::new(false);
static ALT_DOWN: AtomicBool = AtomicBool::new(false);
static SHIFT_DOWN: AtomicBool = AtomicBool::new(false);

/// Classic Kitty `kitty_mod` (`Ctrl+Shift+...`) actions supported by OhmyKitty.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KittyShortcut {
    NewTab,
    CloseWindow,
    NextTab,
    PrevTab,
    NewSplit,
    CycleLayout,
    FontIncrease,
    FontDecrease,
    FontReset,
    ScrollUp,
    ScrollDown,
    ScrollTop,
    ScrollBottom,
}

/// Result of translating a hardware key event.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum KeyOutcome {
    Bytes(Vec<u8>),
    Shortcut(KittyShortcut),
}

/// Translate an `OH_NativeXComponent` hardware `KeyEventData` into VT bytes or a Kitty shortcut.
pub fn translate_key_event(ev: &KeyEventData) -> Option<KeyOutcome> {
    let pressed = ev.action == Action::Down;

    match ev.code {
        KeyCode::CtrlLeft | KeyCode::CtrlRight => {
            CTRL_DOWN.store(pressed, Ordering::Relaxed);
            return None;
        }
        KeyCode::AltLeft | KeyCode::AltRight => {
            ALT_DOWN.store(pressed, Ordering::Relaxed);
            return None;
        }
        KeyCode::ShiftLeft | KeyCode::ShiftRight => {
            SHIFT_DOWN.store(pressed, Ordering::Relaxed);
            return None;
        }
        _ => {}
    }

    if !pressed {
        return None;
    }

    let ctrl = CTRL_DOWN.load(Ordering::Relaxed);
    let alt = ALT_DOWN.load(Ordering::Relaxed);
    let shift = SHIFT_DOWN.load(Ordering::Relaxed);

    // Classic Kitty `Ctrl+Shift+...` shortcuts (when Alt is not held)
    if ctrl && shift && !alt {
        let shortcut = match ev.code {
            KeyCode::T => Some(KittyShortcut::NewTab),
            KeyCode::W => Some(KittyShortcut::CloseWindow),
            KeyCode::DpadRight | KeyCode::RightBracket => Some(KittyShortcut::NextTab),
            KeyCode::DpadLeft | KeyCode::LeftBracket => Some(KittyShortcut::PrevTab),
            KeyCode::Enter => Some(KittyShortcut::NewSplit),
            KeyCode::L => Some(KittyShortcut::CycleLayout),
            KeyCode::Equals => Some(KittyShortcut::FontIncrease),
            KeyCode::Minus => Some(KittyShortcut::FontDecrease),
            KeyCode::Del => Some(KittyShortcut::FontReset),
            KeyCode::DpadUp => Some(KittyShortcut::ScrollUp),
            KeyCode::DpadDown => Some(KittyShortcut::ScrollDown),
            KeyCode::MoveHome => Some(KittyShortcut::ScrollTop),
            KeyCode::MoveEnd => Some(KittyShortcut::ScrollBottom),
            _ => None,
        };
        if let Some(sc) = shortcut {
            return Some(KeyOutcome::Shortcut(sc));
        }
    }

    let mut bytes: Vec<u8> = match ev.code {
        KeyCode::Enter => b"\r".to_vec(),
        KeyCode::Tab => b"\t".to_vec(),
        KeyCode::Del => b"\x7f".to_vec(),
        KeyCode::ForwardDel => b"\x1b[3~".to_vec(),
        KeyCode::Escape => b"\x1b".to_vec(),
        KeyCode::Space => b" ".to_vec(),
        KeyCode::DpadUp => b"\x1b[A".to_vec(),
        KeyCode::DpadDown => b"\x1b[B".to_vec(),
        KeyCode::DpadRight => b"\x1b[C".to_vec(),
        KeyCode::DpadLeft => b"\x1b[D".to_vec(),
        KeyCode::MoveHome => b"\x1b[H".to_vec(),
        KeyCode::MoveEnd => b"\x1b[F".to_vec(),
        KeyCode::PageUp => b"\x1b[5~".to_vec(),
        KeyCode::PageDown => b"\x1b[6~".to_vec(),
        code => {
            let ch = keycode_to_ascii(code, shift)?;
            if ctrl && ch.is_ascii_alphabetic() {
                vec![ch.to_ascii_lowercase() as u8 - b'a' + 1]
            } else {
                vec![ch as u8]
            }
        }
    };

    if alt && !bytes.is_empty() && bytes[0] != 0x1b {
        bytes.insert(0, 0x1b);
    }

    Some(KeyOutcome::Bytes(bytes))
}

fn keycode_to_ascii(code: KeyCode, shift: bool) -> Option<char> {
    let pair = match code {
        KeyCode::A => ('a', 'A'),
        KeyCode::B => ('b', 'B'),
        KeyCode::C => ('c', 'C'),
        KeyCode::D => ('d', 'D'),
        KeyCode::E => ('e', 'E'),
        KeyCode::F => ('f', 'F'),
        KeyCode::G => ('g', 'G'),
        KeyCode::H => ('h', 'H'),
        KeyCode::I => ('i', 'I'),
        KeyCode::J => ('j', 'J'),
        KeyCode::K => ('k', 'K'),
        KeyCode::L => ('l', 'L'),
        KeyCode::M => ('m', 'M'),
        KeyCode::N => ('n', 'N'),
        KeyCode::O => ('o', 'O'),
        KeyCode::P => ('p', 'P'),
        KeyCode::Q => ('q', 'Q'),
        KeyCode::R => ('r', 'R'),
        KeyCode::S => ('s', 'S'),
        KeyCode::T => ('t', 'T'),
        KeyCode::U => ('u', 'U'),
        KeyCode::V => ('v', 'V'),
        KeyCode::W => ('w', 'W'),
        KeyCode::X => ('x', 'X'),
        KeyCode::Y => ('y', 'Y'),
        KeyCode::Z => ('z', 'Z'),
        KeyCode::Key0 => ('0', ')'),
        KeyCode::Key1 => ('1', '!'),
        KeyCode::Key2 => ('2', '@'),
        KeyCode::Key3 => ('3', '#'),
        KeyCode::Key4 => ('4', '$'),
        KeyCode::Key5 => ('5', '%'),
        KeyCode::Key6 => ('6', '^'),
        KeyCode::Key7 => ('7', '&'),
        KeyCode::Key8 => ('8', '*'),
        KeyCode::Key9 => ('9', '('),
        KeyCode::Grave => ('`', '~'),
        KeyCode::Minus => ('-', '_'),
        KeyCode::Equals => ('=', '+'),
        KeyCode::LeftBracket => ('[', '{'),
        KeyCode::RightBracket => (']', '}'),
        KeyCode::Backslash => ('\\', '|'),
        KeyCode::Semicolon => (';', ':'),
        KeyCode::Apostrophe => ('\'', '"'),
        KeyCode::Comma => (',', '<'),
        KeyCode::Period => ('.', '>'),
        KeyCode::Slash => ('/', '?'),
        _ => return None,
    };
    Some(if shift { pair.1 } else { pair.0 })
}
