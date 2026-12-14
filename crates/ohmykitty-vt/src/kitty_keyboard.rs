//! Kitty Keyboard Protocol (CSI u) encoder for unambiguous key reporting (Neovim/Emacs/Zellij).

/// Modifier bitmask defined by the Kitty Keyboard Protocol spec:
/// `1 + (shift ? 1 : 0) + (alt ? 2 : 0) + (ctrl ? 4 : 0) + (super ? 8 : 0)`.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct KeyModifiers {
    pub shift: bool,
    pub alt: bool,
    pub ctrl: bool,
    pub super_key: bool,
}

impl KeyModifiers {
    pub fn is_empty(&self) -> bool {
        !self.shift && !self.alt && !self.ctrl && !self.super_key
    }

    pub fn kitty_param(&self) -> u8 {
        let mut mask = 0u8;
        if self.shift {
            mask |= 1;
        }
        if self.alt {
            mask |= 2;
        }
        if self.ctrl {
            mask |= 4;
        }
        if self.super_key {
            mask |= 8;
        }
        1 + mask
    }
}

/// Encode a Unicode codepoint using the Kitty Keyboard Protocol (`CSI <codepoint>;<mods>u`).
/// Falls back to legacy encoding when `kitty_mode` is disabled.
pub fn encode_key_csi_u(codepoint: u32, mods: KeyModifiers, kitty_mode: bool) -> Vec<u8> {
    if !kitty_mode {
        if mods.ctrl && (b'a' as u32..=b'z' as u32).contains(&codepoint) {
            let mut out = vec![(codepoint as u8) - b'a' + 1];
            if mods.alt {
                out.insert(0, 0x1b);
            }
            return out;
        }
        if let Some(ch) = char::from_u32(codepoint) {
            let mut buf = [0u8; 4];
            let mut out = ch.encode_utf8(&mut buf).as_bytes().to_vec();
            if mods.alt {
                out.insert(0, 0x1b);
            }
            return out;
        }
        return Vec::new();
    }

    if mods.is_empty() {
        format!("\x1b[{codepoint}u").into_bytes()
    } else {
        format!("\x1b[{codepoint};{}u", mods.kitty_param()).into_bytes()
    }
}

/// Encode special keys (Esc=27, Enter=13, Tab=9, Backspace=127) under Kitty Keyboard Protocol.
pub fn encode_special_key(codepoint: u32, mods: KeyModifiers, kitty_mode: bool) -> Vec<u8> {
    if kitty_mode && (!mods.is_empty() || codepoint == 27) {
        encode_key_csi_u(codepoint, mods, true)
    } else {
        vec![codepoint as u8]
    }
}
