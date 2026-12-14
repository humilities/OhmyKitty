//! Kitty-compatible OSC extensions parser:
//! - **OSC 52**: Clipboard write (`ESC ] 52 ; c ; <base64> BEL/ST`) for remote vim/tmux/shell copy
//! - **OSC 99**: Kitty Desktop Notifications (`ESC ] 99 ; <meta> ; <payload> BEL/ST`)
//! - **OSC 7770**: OhmyKitty Remote Control (`ESC ] 7770 ; <omk-script> BEL/ST`)

use base64::Engine;

/// Structured event extracted from Kitty/OhmyKitty OSC escape sequences.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum OscExtensionEvent {
    /// Remote program requested copying UTF-8 text into the host clipboard (`OSC 52`).
    ClipboardSet(String),
    /// Remote program sent a Kitty Desktop Notification (`OSC 99`).
    Notify { title: String, body: String },
    /// Remote script sent an OMK-IR control script (`OSC 7770`).
    RemoteOmk(String),
}

/// Stateful stream scanner that extracts `OSC 52`, `OSC 99`, and `OSC 7770` while
/// forwarding all other VT/OSC sequences untouched.
pub struct OscExtensionParser {
    state: State,
    buf: Vec<u8>,
    events: Vec<OscExtensionEvent>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum State {
    Normal,
    SawEsc,
    InOsc,
    InOscSawEsc,
}

impl Default for OscExtensionParser {
    fn default() -> Self {
        Self::new()
    }
}

impl OscExtensionParser {
    pub fn new() -> Self {
        Self {
            state: State::Normal,
            buf: Vec::new(),
            events: Vec::new(),
        }
    }

    pub fn drain_events(&mut self) -> Vec<OscExtensionEvent> {
        std::mem::take(&mut self.events)
    }

    /// Filter incoming bytes: consumes `OSC 52`/`99`/`7770` into `self.events` and
    /// returns the remaining bytes to pass to `alacritty_terminal`.
    pub fn filter_bytes(&mut self, input: &[u8]) -> Vec<u8> {
        let mut out = Vec::with_capacity(input.len());
        for &b in input {
            match self.state {
                State::Normal => {
                    if b == 0x1b {
                        self.state = State::SawEsc;
                    } else {
                        out.push(b);
                    }
                }
                State::SawEsc => {
                    if b == b']' {
                        self.buf.clear();
                        self.state = State::InOsc;
                    } else {
                        out.push(0x1b);
                        if b == 0x1b {
                            self.state = State::SawEsc;
                        } else {
                            out.push(b);
                            self.state = State::Normal;
                        }
                    }
                }
                State::InOsc => {
                    if b == 0x07 {
                        // BEL terminator
                        if !self.try_handle_osc() {
                            out.push(0x1b);
                            out.push(b']');
                            out.extend_from_slice(&self.buf);
                            out.push(0x07);
                        }
                        self.buf.clear();
                        self.state = State::Normal;
                    } else if b == 0x1b {
                        self.state = State::InOscSawEsc;
                    } else if self.buf.len() < 131_072 {
                        self.buf.push(b);
                    }
                }
                State::InOscSawEsc => {
                    if b == b'\\' {
                        // ST (`ESC \`) terminator
                        if !self.try_handle_osc() {
                            out.push(0x1b);
                            out.push(b']');
                            out.extend_from_slice(&self.buf);
                            out.push(0x1b);
                            out.push(b'\\');
                        }
                        self.buf.clear();
                        self.state = State::Normal;
                    } else {
                        self.buf.push(0x1b);
                        if b == 0x1b {
                            self.state = State::InOscSawEsc;
                        } else {
                            self.buf.push(b);
                            self.state = State::InOsc;
                        }
                    }
                }
            }
        }
        out
    }

    /// Return `true` if the OSC payload was one of our handled extensions (`52`, `99`, `7770`).
    fn try_handle_osc(&mut self) -> bool {
        let Ok(raw) = std::str::from_utf8(&self.buf) else {
            return false;
        };
        let Some((code, rest)) = raw.split_once(';') else {
            return false;
        };

        match code {
            "52" => {
                // Format: 52 ; <selection> ; <base64>
                if let Some((_sel, b64)) = rest.split_once(';') {
                    let clean: String = b64.chars().filter(|c| !c.is_whitespace()).collect();
                    if clean != "?" && !clean.is_empty() {
                        if let Ok(decoded) =
                            base64::engine::general_purpose::STANDARD.decode(clean.as_bytes())
                        {
                            if let Ok(text) = String::from_utf8(decoded) {
                                self.events.push(OscExtensionEvent::ClipboardSet(text));
                            }
                        }
                    }
                }
                true
            }
            "99" => {
                // Format: 99 ; <meta> ; <payload>
                let (meta, payload) = rest.split_once(';').unwrap_or(("", rest));
                let is_body = meta.split(':').any(|kv| kv == "p=body");
                if !payload.is_empty() {
                    if is_body {
                        self.events.push(OscExtensionEvent::Notify {
                            title: String::new(),
                            body: payload.to_string(),
                        });
                    } else {
                        self.events.push(OscExtensionEvent::Notify {
                            title: payload.to_string(),
                            body: String::new(),
                        });
                    }
                }
                true
            }
            "7770" => {
                let script = rest.trim();
                if !script.is_empty() {
                    self.events
                        .push(OscExtensionEvent::RemoteOmk(script.to_string()));
                }
                true
            }
            _ => false,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_osc52_osc99_and_osc7770_while_passing_regular_text() {
        let mut p = OscExtensionParser::new();
        let input = b"hi \x1b]52;c;SGVsbG8gT2hteUtpdHR5\x07\x1b]99;;Build OK!\x1b\\\x1b]7770;theme dracula; mark ERROR\x1b\\bye";
        let clean = p.filter_bytes(input);
        assert_eq!(clean, b"hi bye");
        let evs = p.drain_events();
        assert_eq!(
            evs,
            vec![
                OscExtensionEvent::ClipboardSet("Hello OhmyKitty".to_string()),
                OscExtensionEvent::Notify {
                    title: "Build OK!".to_string(),
                    body: String::new()
                },
                OscExtensionEvent::RemoteOmk("theme dracula; mark ERROR".to_string()),
            ]
        );
    }

    #[test]
    fn forwards_standard_osc0_window_title_untouched() {
        let mut p = OscExtensionParser::new();
        let input = b"\x1b]0;my-title\x07ok";
        let clean = p.filter_bytes(input);
        assert_eq!(clean, input);
        assert!(p.drain_events().is_empty());
    }
}
